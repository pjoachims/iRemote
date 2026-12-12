/*
 * AirRemote-S3: BLE-to-USB HID Bridge (Relative Mouse + Absolute Tablet + Keyboard + Media Keys)
 * Target: ESP32-S3 (native USB-OTG port, TinyUSB + BLE, esp32:esp32 4.x)
 *
 * Build flags (arduino-cli):
 *   esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=huge_app
 */

#include <Arduino.h>
#include "USB.h"
#include "USBHID.h"
#include "USBHIDMouse.h"
#include "USBHIDKeyboard.h"
#include "USBHIDConsumerControl.h"
#include <BLE.h>

// Shared BLE UUIDs (must match iOS HIDProtocol.swift)
static const char* DEVICE_NAME       = "AirRemote-S3";
static const char* SERVICE_UUID      = "A1B20001-5EED-4C0D-9A11-E53000000001";
static const char* COMMAND_CHAR_UUID = "A1B20002-5EED-4C0D-9A11-E53000000001";
static const char* STATUS_CHAR_UUID  = "A1B20003-5EED-4C0D-9A11-E53000000001";

// Absolute Stylus / Digitizer Pen HID device (Report ID 8, 0..32767)
// Uses Usage Page 0x0D (Digitizer/Pen) so it NEVER collides with Relative Mouse buttons!
static const uint8_t HID_REPORT_ID_TABLET = 8;

static const uint8_t tablet_report_descriptor[] = {
  0x05, 0x0D,                    // Usage Page (Digitizer)
  0x09, 0x02,                    // Usage (Pen)
  0xA1, 0x01,                    // Collection (Application)
  0x85, HID_REPORT_ID_TABLET,    //   Report ID (8)
  0x09, 0x20,                    //   Usage (Stylus)
  0xA1, 0x00,                    //   Collection (Physical)
  0x09, 0x42,                    //     Usage (Tip Switch)
  0x09, 0x32,                    //     Usage (In Range)
  0x15, 0x00,                    //     Logical Minimum (0)
  0x25, 0x01,                    //     Logical Maximum (1)
  0x75, 0x01,                    //     Report Size (1)
  0x95, 0x02,                    //     Report Count (2)
  0x81, 0x02,                    //     Input (Data,Var,Abs)
  0x75, 0x06,                    //     Report Size (6)
  0x95, 0x01,                    //     Report Count (1)
  0x81, 0x03,                    //     Input (Const,Var,Abs)
  0x05, 0x01,                    //     Usage Page (Generic Desktop)
  0x09, 0x30,                    //     Usage (X)
  0x09, 0x31,                    //     Usage (Y)
  0x15, 0x00,                    //     Logical Minimum (0)
  0x26, 0xFF, 0x7F,              //     Logical Maximum (32767)
  0x35, 0x00,                    //     Physical Minimum (0)
  0x46, 0xFF, 0x7F,              //     Physical Maximum (32767)
  0x75, 0x10,                    //     Report Size (16)
  0x95, 0x02,                    //     Report Count (2)
  0x81, 0x02,                    //     Input (Data,Var,Abs)
  0xC0,                          //   End Collection
  0xC0                           // End Collection
};

typedef struct __attribute__((packed)) {
  uint8_t flags;     // bit 0 = Tip Switch (pen down), bit 1 = In Range (hovering)
  uint16_t x;
  uint16_t y;
} hid_tablet_report_t;

class USBHIDTablet : public USBHIDDevice {
public:
  USBHIDTablet() : _hid(), _lastX(16384), _lastY(16384) {
    static bool initialized = false;
    if (!initialized) {
      initialized = true;
      _hid.addDevice(this, sizeof(tablet_report_descriptor));
    }
  }

  void begin() {
    _hid.begin();
  }

  uint16_t _onGetDescriptor(uint8_t* dst) override {
    memcpy(dst, tablet_report_descriptor, sizeof(tablet_report_descriptor));
    return sizeof(tablet_report_descriptor);
  }

  void send(uint8_t penDown, uint16_t x, uint16_t y, bool inRange = true) {
    if (x > 32767) x = 32767;
    if (y > 32767) y = 32767;
    _lastX = x;
    _lastY = y;
    uint8_t flags = (inRange ? 0x02 : 0x00) | ((penDown & 0x01) ? 0x01 : 0x00);
    hid_tablet_report_t report = { .flags = flags, .x = x, .y = y };
    _hid.SendReport(HID_REPORT_ID_TABLET, &report, sizeof(report));
  }

  void releaseAll() {
    hid_tablet_report_t report = { .flags = 0x00, .x = _lastX, .y = _lastY };
    _hid.SendReport(HID_REPORT_ID_TABLET, &report, sizeof(report));
  }

private:
  USBHID _hid;
  uint16_t _lastX;
  uint16_t _lastY;
};

USBHIDMouse Mouse;
USBHIDTablet Tablet;
USBHIDKeyboard Keyboard;
USBHIDConsumerControl ConsumerControl;

struct BlePacket {
  uint8_t len;
  uint8_t data[24];
};

static QueueHandle_t packetQueue = nullptr;
static BLEServer bleServer;
static BLECharacteristic statusChar;
static volatile bool bleConnected = false;
static volatile bool needsReleaseAll = false;
static uint32_t packetsHandled = 0;

static void releaseAllInputs() {
  Mouse.release(MOUSE_LEFT | MOUSE_RIGHT | MOUSE_MIDDLE);
  Tablet.releaseAll();
  Keyboard.releaseAll();
  ConsumerControl.release();
}

static void sendRawHidKey(uint8_t modifiers, uint8_t usageId, uint8_t action) {
  if (action == 0x00) {
    Keyboard.releaseAll();
    return;
  }

  KeyReport report = {0};
  report.modifiers = modifiers;
  report.reserved = 0;
  report.keys[0] = usageId;
  Keyboard.sendReport(&report);

  if (action == 0x02) { // Tap
    delay(12);
    KeyReport empty = {0};
    Keyboard.sendReport(&empty);
  }
}

static void handlePacket(const BlePacket& pkt) {
  if (pkt.len < 1) return;
  const uint8_t opcode = pkt.data[0];
  packetsHandled++;

  switch (opcode) {
    case 0x01: { // Relative mouse move + wheel + pan: [0x01, dx, dy, wheel?, pan?]
      if (pkt.len < 3) return;
      int8_t dx    = static_cast<int8_t>(pkt.data[1]);
      int8_t dy    = static_cast<int8_t>(pkt.data[2]);
      int8_t wheel = (pkt.len >= 4) ? static_cast<int8_t>(pkt.data[3]) : 0;
      int8_t pan   = (pkt.len >= 5) ? static_cast<int8_t>(pkt.data[4]) : 0;
      Mouse.move(dx, dy, wheel, pan);
      break;
    }

    case 0x02: { // Relative mouse button: [0x02, buttonMask, action]
      if (pkt.len < 3) return;
      uint8_t mask = pkt.data[1];
      uint8_t action = pkt.data[2];
      if (action == 0x00) {
        Mouse.release(mask);
      } else if (action == 0x01) {
        Mouse.press(mask);
      } else if (action == 0x02) {
        Mouse.click(mask);
      } else if (action == 0x03) {
        Mouse.click(mask);
        delay(60);
        Mouse.click(mask);
      }
      break;
    }

    case 0x03: { // Keyboard HID report: [0x03, modifiers, usageId, action]
      if (pkt.len < 4) return;
      sendRawHidKey(pkt.data[1], pkt.data[2], pkt.data[3]);
      break;
    }

    case 0x04: { // Consumer control (media): [0x04, usageLow, usageHigh]
      if (pkt.len < 3) return;
      uint16_t usage = static_cast<uint16_t>(pkt.data[1]) | (static_cast<uint16_t>(pkt.data[2]) << 8);
      ConsumerControl.press(usage);
      delay(15);
      ConsumerControl.release();
      break;
    }

    case 0x05: { // Type UTF-8/ASCII text chunk: [0x05, bytes...]
      if (pkt.len < 2) return;
      for (uint8_t i = 1; i < pkt.len; i++) {
        uint8_t ch = pkt.data[i];
        if (ch == '\n') {
          Keyboard.write(KEY_RETURN);
        } else if (ch >= 0x20 && ch <= 0x7E) {
          Keyboard.write(ch);
        }
        delay(4);
      }
      break;
    }

    case 0x06: { // Safety release all
      releaseAllInputs();
      break;
    }

    case 0x07: { // Absolute digitizer stylus: [0x07, flags, xLo, xHi, yLo, yHi]
                 // flags: 0x81 = atomic hover-teleport -> pen down
                 //        0x01 = pen down move
                 //        0x02 = hover cursor (in-range, pen up — moves Mac cursor without clicking!)
                 //        0x00 = pen up + leave proximity (cleanly hands back to Air Motion mouse!)
      if (pkt.len < 6) return;
      uint8_t flags = pkt.data[1];
      uint16_t x = static_cast<uint16_t>(pkt.data[2]) | (static_cast<uint16_t>(pkt.data[3]) << 8);
      uint16_t y = static_cast<uint16_t>(pkt.data[4]) | (static_cast<uint16_t>(pkt.data[5]) << 8);
      if (flags & 0x80) {
        Tablet.send(0, x, y, true);
        delay(8);
        Tablet.send(1, x, y, true);
      } else if (flags & 0x01) {
        Tablet.send(1, x, y, true);
      } else if (flags & 0x02) {
        Tablet.send(0, x, y, true);
      } else {
        Tablet.send(0, x, y, true);
        delay(4);
        Tablet.send(0, x, y, false);
      }
      break;
    }

    default:
      break;
  }
}

static void runWiggleTest() {
  Serial.println("[TEST] Wiggling cursor in a small square...");
  const int steps = 10;
  for (int i = 0; i < steps; i++) { Mouse.move(3, 0); delay(10); }
  for (int i = 0; i < steps; i++) { Mouse.move(0, 3); delay(10); }
  for (int i = 0; i < steps; i++) { Mouse.move(-3, 0); delay(10); }
  for (int i = 0; i < steps; i++) { Mouse.move(0, -3); delay(10); }
  Serial.println("[TEST] Done.");
}

static void handleSerialConsole() {
  if (!Serial.available()) return;
  String line = Serial.readStringUntil('\n');
  line.trim();
  if (line.equalsIgnoreCase("ping")) {
    Serial.printf("pong AirRemote-S3 ble=%s stack=%s packets=%lu\n",
                  bleConnected ? "connected" : "advertising",
                  BLE.getStackName(),
                  static_cast<unsigned long>(packetsHandled));
  } else if (line.equalsIgnoreCase("wiggle")) {
    runWiggleTest();
  } else if (line.equalsIgnoreCase("release")) {
    releaseAllInputs();
    Serial.println("[OK] Released all inputs");
  } else if (line.length() > 0) {
    Serial.println("Commands: ping | wiggle | release");
  }
}

void setup() {
  Serial.begin(115200);

  // Initialize USB HID composite interfaces (RelMouse + AbsTablet + Keyboard + Media + CDC)
  USB.productName("AirRemote-S3 Bridge");
  USB.manufacturerName("AirRemote");
  Mouse.begin();
  Tablet.begin();
  Keyboard.begin();
  ConsumerControl.begin();
  USB.begin();

  packetQueue = xQueueCreate(96, sizeof(BlePacket));

  // Initialize BLE GATT Server (ESP32 Arduino 4.x unified BLE API)
  BLE.begin(DEVICE_NAME);
  bleServer = BLE.createServer();
  bleServer.advertiseOnDisconnect(true);

  bleServer.onConnect([](BLEServer &server, const BLEConnInfo &conn) {
    bleConnected = true;
    Serial.println("[BLE] Client connected");
  });

  bleServer.onDisconnect([](BLEServer &server, const BLEConnInfo &conn, uint8_t reason) {
    bleConnected = false;
    needsReleaseAll = true;
    Serial.printf("[BLE] Client disconnected (reason=0x%02X)\n", reason);
  });

  BLEService service = bleServer.createService(BLEUUID(SERVICE_UUID));

  BLECharacteristic commandChar = service.createCharacteristic(
    BLEUUID(COMMAND_CHAR_UUID),
    BLEProperty::Write | BLEProperty::WriteNR,
    BLEPermission::WriteOpen
  );

  commandChar.onWrite([](BLECharacteristic &chr, const BLEConnInfo &conn) {
    size_t len = 0;
    const uint8_t *raw = chr.getValue(&len);
    if (!raw || len == 0 || !packetQueue) return;

    BlePacket pkt;
    pkt.len = (len > sizeof(pkt.data)) ? sizeof(pkt.data) : static_cast<uint8_t>(len);
    memcpy(pkt.data, raw, pkt.len);
    xQueueSend(packetQueue, &pkt, 0);
  });

  statusChar = service.createCharacteristic(
    BLEUUID(STATUS_CHAR_UUID),
    BLEProperty::Read | BLEProperty::Notify,
    BLEPermission::ReadOpen
  );
  statusChar.setValue(String("USB-HID + Tablet Ready"));

  bleServer.start();

  BLEAdvertising adv = BLE.getAdvertising();
  adv.addServiceUUID(BLEUUID(SERVICE_UUID));
  adv.setName(DEVICE_NAME);
  adv.setScanResponse(true);
  adv.setMinPreferred(0x06);
  adv.setMaxPreferred(0x0C);
  BLE.startAdvertising();

  delay(400);
  Serial.println("[BOOT] AirRemote-S3 USB-HID + Absolute Tablet + BLE bridge ready!");
}

void loop() {
  if (needsReleaseAll) {
    needsReleaseAll = false;
    releaseAllInputs();
  }

  BlePacket pkt;
  while (xQueueReceive(packetQueue, &pkt, 0) == pdTRUE) {
    handlePacket(pkt);
  }

  handleSerialConsole();
  delay(1);
}
