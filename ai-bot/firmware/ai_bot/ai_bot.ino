/**
 * AI Bot - ESP32-DevKitC-32E BLE Motor & ToF Safety Firmware
 *
 * ハードウェア構成:
 *   - MCU: ESP32-DevKitC-32E
 *   - Motor Driver: TB6612FNG (左=A, 右=B)
 *   - ToF Sensor x4: VL53L0X
 *       水平前: XSHUT GPIO16 -> 0x30 / 水平後: XSHUT GPIO17 -> 0x31
 *       下向き前: XSHUT GPIO23 -> 0x32 / 下向き後: XSHUT GPIO4 -> 0x33 (玄関段差防止)
 *
 * 必要な Arduino ライブラリ:
 *   - ESP32 Arduino Core (標準 BLEDevice.h / Wire.h 含む, Core 2.x / 3.x 両対応)
 *   - Adafruit_VL53L0X (by Adafruit)
 */

#include <Arduino.h>
#include <Wire.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <Adafruit_VL53L0X.h>

// ============================================================================
// ピンアサイン (ai-bot/hardware/wiring.md と完全一致)
// ============================================================================
// 左モーター (Channel A)
constexpr int PIN_AIN1 = 25;
constexpr int PIN_AIN2 = 26;
constexpr int PIN_PWMA = 27;

// 右モーター (Channel B)
constexpr int PIN_BIN1 = 14;
constexpr int PIN_BIN2 = 13;
constexpr int PIN_PWMB = 32;

// モータードライバ STBY
constexpr int PIN_STBY = 33;

// I2C & VL53L0X XSHUT
constexpr int PIN_I2C_SDA             = 21;
constexpr int PIN_I2C_SCL             = 22;
constexpr int PIN_XSHUT_FRONT         = 16; // 画面側・水平 (前面) -> 0x30
constexpr int PIN_XSHUT_REAR          = 17; // 背面カメラ側・水平 (後面) -> 0x31
constexpr int PIN_XSHUT_CLIFF_FRONT   = 23; // 玄関段差防止・下向き (前) -> 0x32
constexpr int PIN_XSHUT_CLIFF_REAR    = 4;  // 玄関段差防止・下向き (後) -> 0x33

// ステータス LED
constexpr int PIN_STATUS_LED = 18;

// VL53L0X リマップ後 I2C アドレス
constexpr uint8_t ADDR_VL53_FRONT       = 0x30;
constexpr uint8_t ADDR_VL53_REAR        = 0x31;
constexpr uint8_t ADDR_VL53_CLIFF_FRONT = 0x32;
constexpr uint8_t ADDR_VL53_CLIFF_REAR  = 0x33;

// ============================================================================
// BLE GATT UUID 定義 (ai-bot/docs/architecture.md と完全一致)
// ============================================================================
static const char* DEVICE_NAME       = "AI-Bot-ESP32";
static const char* SERVICE_UUID      = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
static const char* CHAR_CMD_UUID     = "6e400002-b5a3-f393-e0a9-e50e24dcca9e";
static const char* CHAR_TELEM_UUID   = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";

// ============================================================================
// PWM (LEDC) 設定 - ESP32 Arduino Core 2.x / 3.x 両対応
// ============================================================================
constexpr uint32_t PWM_FREQ_HZ   = 20000;
constexpr uint8_t  PWM_RES_BITS  = 8;      // 0..255
constexpr uint8_t  LEDC_CH_LEFT  = 0;
constexpr uint8_t  LEDC_CH_RIGHT = 1;

inline void setupPwmPin(int pin, uint8_t channel) {
#if defined(ESP_ARDUINO_VERSION_MAJOR) && (ESP_ARDUINO_VERSION_MAJOR >= 3)
  ledcAttach(pin, PWM_FREQ_HZ, PWM_RES_BITS);
  (void)channel;
#else
  ledcSetup(channel, PWM_FREQ_HZ, PWM_RES_BITS);
  ledcAttachPin(pin, channel);
#endif
}

inline void writePwmPin(int pin, uint8_t channel, uint32_t duty) {
#if defined(ESP_ARDUINO_VERSION_MAJOR) && (ESP_ARDUINO_VERSION_MAJOR >= 3)
  ledcWrite(pin, duty);
  (void)channel;
#else
  ledcWrite(channel, duty);
  (void)pin;
#endif
}

// ============================================================================
// 安全・制御パラメータ
// ============================================================================
constexpr uint32_t BLE_WATCHDOG_MS      = 500;  // コマンド途絶で自動停止
constexpr uint32_t RAMP_INTERVAL_MS     = 20;   // ソフトスタート周期
constexpr int      RAMP_MAX_STEP        = 10;   // 1周期あたりの最大変化量 (%)
constexpr uint32_t TOF_READ_INTERVAL_MS = 50;   // ToF 読取周期 (20Hz)
constexpr uint32_t TELEM_INTERVAL_MS    = 100;  // Notify 周期 (10Hz)
constexpr uint16_t OBSTACLE_STOP_MM     = 150;  // 衝突ガード距離 (mm)
constexpr uint16_t CLIFF_STOP_MM        = 90;   // 玄関段差ガード距離 (mm: 平坦床~40mm)
constexpr uint16_t TOF_INVALID_MM       = 0xFFFF;

// テレメトリ safety_flags (Byte 4) ビット定義
constexpr uint8_t FLAG_FRONT_BLOCKED = (1 << 0);
constexpr uint8_t FLAG_REAR_BLOCKED  = (1 << 1);
constexpr uint8_t FLAG_WATCHDOG_STOP = (1 << 2);
constexpr uint8_t FLAG_ESTOP_ACTIVE  = (1 << 3);
constexpr uint8_t FLAG_FRONT_TOF_OK  = (1 << 4);
constexpr uint8_t FLAG_REAR_TOF_OK   = (1 << 5);
constexpr uint8_t FLAG_CLIFF_FRONT   = (1 << 6);
constexpr uint8_t FLAG_CLIFF_REAR    = (1 << 7);

// テレメトリ safety_flags2 (Byte 5) ビット定義
constexpr uint8_t FLAG2_CLIFF_FRONT_OK = (1 << 0);
constexpr uint8_t FLAG2_CLIFF_REAR_OK  = (1 << 1);

// コマンド flags ビット定義
constexpr uint8_t CMD_FLAG_ESTOP       = (1 << 0);
constexpr uint8_t CMD_FLAG_BYPASS_TOF  = (1 << 1);

// ============================================================================
// グローバル状態
// ============================================================================
Adafruit_VL53L0X loxFront;
Adafruit_VL53L0X loxRear;
Adafruit_VL53L0X loxCliffFront;
Adafruit_VL53L0X loxCliffRear;
bool frontTofAvailable      = false;
bool rearTofAvailable       = false;
bool cliffFrontAvailable    = false;
bool cliffRearAvailable     = false;

uint16_t frontDistMm      = TOF_INVALID_MM;
uint16_t rearDistMm       = TOF_INVALID_MM;
uint16_t cliffFrontDistMm = TOF_INVALID_MM;
uint16_t cliffRearDistMm  = TOF_INVALID_MM;

volatile int8_t  targetLeftPct  = 0;
volatile int8_t  targetRightPct = 0;
volatile uint8_t cmdFlags       = 0;
volatile uint32_t lastCmdMs     = 0;
volatile bool    bleConnected   = false;
volatile bool    estopRequested = false;

int currentLeftPct  = 0;
int currentRightPct = 0;

uint8_t safetyFlags  = 0;
uint8_t safetyFlags2 = 0;

// BLE コールバック (Core 0) と loop() (Core 1) 間の同期用
portMUX_TYPE cmdMux = portMUX_INITIALIZER_UNLOCKED;

// シリアル単体デバッグ用モード
volatile bool serialTestActive = false;
uint32_t      serialTestUntil  = 0;

BLECharacteristic* pTelemetryChar = nullptr;

// ============================================================================
// モーター駆動ヘルパー
// ============================================================================
void applyMotorChannel(int in1Pin, int in2Pin, int pwmPin, uint8_t ledcCh, int pct) {
  pct = constrain(pct, -100, 100);
  if (pct > 0) {
    digitalWrite(in1Pin, HIGH);
    digitalWrite(in2Pin, LOW);
  } else if (pct < 0) {
    digitalWrite(in1Pin, LOW);
    digitalWrite(in2Pin, HIGH);
  } else {
    digitalWrite(in1Pin, LOW);
    digitalWrite(in2Pin, LOW);
  }
  uint32_t duty = (pct == 0) ? 0 : static_cast<uint32_t>(map(abs(pct), 1, 100, 45, 255));
  writePwmPin(pwmPin, ledcCh, duty);
}

void hardStopMotors() {
  portENTER_CRITICAL(&cmdMux);
  targetLeftPct   = 0;
  targetRightPct  = 0;
  estopRequested  = false;
  portEXIT_CRITICAL(&cmdMux);
  currentLeftPct  = 0;
  currentRightPct = 0;
  applyMotorChannel(PIN_AIN1, PIN_AIN2, PIN_PWMA, LEDC_CH_LEFT, 0);
  applyMotorChannel(PIN_BIN1, PIN_BIN2, PIN_PWMB, LEDC_CH_RIGHT, 0);
  digitalWrite(PIN_STBY, LOW);
}

int stepToward(int current, int target, int maxStep) {
  if (current < target) {
    return min(current + maxStep, target);
  }
  if (current > target) {
    return max(current - maxStep, target);
  }
  return current;
}

// ============================================================================
// BLE コールバック
// ============================================================================
class BotServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) override {
    (void)pServer;
    portENTER_CRITICAL(&cmdMux);
    bleConnected   = true;
    lastCmdMs      = millis();
    estopRequested = false;
    portEXIT_CRITICAL(&cmdMux);
    Serial.println("[BLE] Connected");
  }

  void onDisconnect(BLEServer* pServer) override {
    portENTER_CRITICAL(&cmdMux);
    bleConnected   = false;
    targetLeftPct  = 0;
    targetRightPct = 0;
    estopRequested = true;
    portEXIT_CRITICAL(&cmdMux);
    Serial.println("[BLE] Disconnected -> Stopping motors, restarting advertising");
    pServer->getAdvertising()->start();
  }
};

class CommandCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    auto val = pCharacteristic->getValue();
    if (val.length() < 4) {
      return;
    }
    const uint8_t* data = reinterpret_cast<const uint8_t*>(val.c_str());
    if (data[0] != 0xA5) {
      return;
    }

    int8_t left  = static_cast<int8_t>(data[1]);
    int8_t right = static_cast<int8_t>(data[2]);
    uint8_t flags = data[3];

    left  = constrain(left,  static_cast<int8_t>(-100), static_cast<int8_t>(100));
    right = constrain(right, static_cast<int8_t>(-100), static_cast<int8_t>(100));

    portENTER_CRITICAL(&cmdMux);
    serialTestActive = false;
    targetLeftPct    = left;
    targetRightPct   = right;
    cmdFlags         = flags;
    lastCmdMs        = millis();
    if (flags & CMD_FLAG_ESTOP) {
      estopRequested = true;
    }
    portEXIT_CRITICAL(&cmdMux);
  }
};

// ============================================================================
// ToF センサー (VL53L0X × 4: 水平前後 + 下向き前後) 初期化＆読取
// ============================================================================
void initToFSensors() {
  pinMode(PIN_XSHUT_FRONT, OUTPUT);
  pinMode(PIN_XSHUT_REAR, OUTPUT);
  pinMode(PIN_XSHUT_CLIFF_FRONT, OUTPUT);
  pinMode(PIN_XSHUT_CLIFF_REAR, OUTPUT);

  // 一旦 4 つすべてシャットダウン
  digitalWrite(PIN_XSHUT_FRONT, LOW);
  digitalWrite(PIN_XSHUT_REAR, LOW);
  digitalWrite(PIN_XSHUT_CLIFF_FRONT, LOW);
  digitalWrite(PIN_XSHUT_CLIFF_REAR, LOW);
  delay(20);

  // 1) Front 水平を先に起動し 0x30 へリマップ
  digitalWrite(PIN_XSHUT_FRONT, HIGH);
  delay(20);
  if (loxFront.begin(ADDR_VL53_FRONT, false, &Wire)) {
    frontTofAvailable = true;
    loxFront.startRangeContinuous();
    Serial.println("[ToF] Front VL53L0X OK (0x30)");
  } else {
    Serial.println("[ToF] Front VL53L0X NOT FOUND (continuing gracefully)");
  }

  // 2) Rear 水平を起動し 0x31 へリマップ
  digitalWrite(PIN_XSHUT_REAR, HIGH);
  delay(20);
  if (loxRear.begin(ADDR_VL53_REAR, false, &Wire)) {
    rearTofAvailable = true;
    loxRear.startRangeContinuous();
    Serial.println("[ToF] Rear VL53L0X OK (0x31)");
  } else {
    Serial.println("[ToF] Rear VL53L0X NOT FOUND (continuing gracefully)");
  }

  // 3) Cliff Front (前下向き) を起動し 0x32 へリマップ
  digitalWrite(PIN_XSHUT_CLIFF_FRONT, HIGH);
  delay(20);
  if (loxCliffFront.begin(ADDR_VL53_CLIFF_FRONT, false, &Wire)) {
    cliffFrontAvailable = true;
    loxCliffFront.startRangeContinuous();
    Serial.println("[ToF] CliffFront VL53L0X OK (0x32)");
  } else {
    Serial.println("[ToF] CliffFront VL53L0X NOT FOUND (continuing gracefully)");
  }

  // 4) Cliff Rear (後下向き) を起動し 0x33 へリマップ
  digitalWrite(PIN_XSHUT_CLIFF_REAR, HIGH);
  delay(20);
  if (loxCliffRear.begin(ADDR_VL53_CLIFF_REAR, false, &Wire)) {
    cliffRearAvailable = true;
    loxCliffRear.startRangeContinuous();
    Serial.println("[ToF] CliffRear VL53L0X OK (0x33)");
  } else {
    Serial.println("[ToF] CliffRear VL53L0X NOT FOUND (continuing gracefully)");
  }
}

bool readSingleToF(Adafruit_VL53L0X& sensor, uint16_t& outMm) {
  if (!sensor.isRangeComplete()) {
    return false; // 計測未完了時は前回値を維持
  }
  uint16_t mm = sensor.readRange();
  if (sensor.timeoutOccurred() || mm == 0 || mm > 2000) {
    outMm = TOF_INVALID_MM; // 障害物が範囲外へ離れた場合はクリア
    return true;
  }
  outMm = mm;
  return true;
}

void updateToFSensors() {
  if (frontTofAvailable) {
    uint16_t d = TOF_INVALID_MM;
    if (readSingleToF(loxFront, d)) {
      frontDistMm = d;
    }
  } else {
    frontDistMm = TOF_INVALID_MM;
  }

  if (rearTofAvailable) {
    uint16_t d = TOF_INVALID_MM;
    if (readSingleToF(loxRear, d)) {
      rearDistMm = d;
    }
  } else {
    rearDistMm = TOF_INVALID_MM;
  }

  if (cliffFrontAvailable) {
    uint16_t d = TOF_INVALID_MM;
    if (readSingleToF(loxCliffFront, d)) {
      cliffFrontDistMm = d;
    }
  } else {
    cliffFrontDistMm = TOF_INVALID_MM;
  }

  if (cliffRearAvailable) {
    uint16_t d = TOF_INVALID_MM;
    if (readSingleToF(loxCliffRear, d)) {
      cliffRearDistMm = d;
    }
  } else {
    cliffRearDistMm = TOF_INVALID_MM;
  }
}

// ============================================================================
// シリアルモニター単体テスト
// ============================================================================
void handleSerialCommands() {
  while (Serial.available() > 0) {
    char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      continue;
    }
    switch (c) {
      case 'f': // 前進 2秒
        portENTER_CRITICAL(&cmdMux);
        targetLeftPct = 55; targetRightPct = 55; cmdFlags = 0;
        serialTestActive = true; serialTestUntil = millis() + 2000;
        portEXIT_CRITICAL(&cmdMux);
        Serial.println("[TEST] Forward 55% (2s)");
        break;
      case 'b': // 後退 2秒
        portENTER_CRITICAL(&cmdMux);
        targetLeftPct = -55; targetRightPct = -55; cmdFlags = 0;
        serialTestActive = true; serialTestUntil = millis() + 2000;
        portEXIT_CRITICAL(&cmdMux);
        Serial.println("[TEST] Backward 55% (2s)");
        break;
      case 'l': // 左旋回 1秒
        portENTER_CRITICAL(&cmdMux);
        targetLeftPct = -50; targetRightPct = 50; cmdFlags = 0;
        serialTestActive = true; serialTestUntil = millis() + 1000;
        portEXIT_CRITICAL(&cmdMux);
        Serial.println("[TEST] Spin Left 50% (1s)");
        break;
      case 'r': // 右旋回 1秒
        portENTER_CRITICAL(&cmdMux);
        targetLeftPct = 50; targetRightPct = -50; cmdFlags = 0;
        serialTestActive = true; serialTestUntil = millis() + 1000;
        portEXIT_CRITICAL(&cmdMux);
        Serial.println("[TEST] Spin Right 50% (1s)");
        break;
      case 's': // 即停止
        portENTER_CRITICAL(&cmdMux);
        serialTestActive = false;
        portEXIT_CRITICAL(&cmdMux);
        hardStopMotors();
        Serial.println("[TEST] STOP");
        break;
      case 't': // ToF & 状態表示
        Serial.printf(
            "[STATUS] BLE=%d Front=%umm Rear=%umm CliffF=%umm CliffR=%umm "
            "L=%d R=%d Flags=0x%02X Flags2=0x%02X\n",
            bleConnected ? 1 : 0, frontDistMm, rearDistMm,
            cliffFrontDistMm, cliffRearDistMm,
            currentLeftPct, currentRightPct, safetyFlags, safetyFlags2);
        break;
      default:
        break;
    }
  }
}

// ============================================================================
// Arduino Setup & Loop
// ============================================================================
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println("\n=== AI Bot ESP32 Booting ===");

  pinMode(PIN_AIN1, OUTPUT);
  pinMode(PIN_AIN2, OUTPUT);
  pinMode(PIN_BIN1, OUTPUT);
  pinMode(PIN_BIN2, OUTPUT);
  pinMode(PIN_STBY, OUTPUT);
  pinMode(PIN_STATUS_LED, OUTPUT);

  setupPwmPin(PIN_PWMA, LEDC_CH_LEFT);
  setupPwmPin(PIN_PWMB, LEDC_CH_RIGHT);
  hardStopMotors();

  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  Wire.setClock(400000);
  initToFSensors();

  BLEDevice::init(DEVICE_NAME);
  BLEServer* pServer = BLEDevice::createServer();
  pServer->setCallbacks(new BotServerCallbacks());

  BLEService* pService = pServer->createService(SERVICE_UUID);
  BLECharacteristic* pCmdChar = pService->createCharacteristic(
      CHAR_CMD_UUID,
      BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  pCmdChar->setCallbacks(new CommandCallbacks());

  pTelemetryChar = pService->createCharacteristic(
      CHAR_TELEM_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  pTelemetryChar->addDescriptor(new BLE2902());

  pService->start();
  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->start();

  Serial.println("[BLE] Advertising as AI-Bot-ESP32");
  Serial.println("Serial test keys: f=forward, b=back, l=left, r=right, s=stop, t=status");
}

void loop() {
  const uint32_t now = millis();

  // 緊急停止・切断要求は Core 1 の loop 先頭で最優先実行
  bool doEstop = false;
  portENTER_CRITICAL(&cmdMux);
  doEstop = estopRequested;
  portEXIT_CRITICAL(&cmdMux);
  if (doEstop) {
    hardStopMotors();
  }

  handleSerialCommands();

  // 1. ToF 読取
  static uint32_t lastTofMs = 0;
  if (now - lastTofMs >= TOF_READ_INTERVAL_MS) {
    lastTofMs = now;
    updateToFSensors();
  }

  // 2. 制御ループ（20ms 周期: ウォッチドッグ + 衝突ガード + ソフトスタート）
  static uint32_t lastRampMs = 0;
  if (now - lastRampMs >= RAMP_INTERVAL_MS) {
    lastRampMs = now;

    // BLE タスクからの指令値をアトミックにスナップショット
    portENTER_CRITICAL(&cmdMux);
    const int8_t   snapTargetL   = targetLeftPct;
    const int8_t   snapTargetR   = targetRightPct;
    const uint8_t  snapCmdFlags  = cmdFlags;
    const uint32_t snapLastCmdMs = lastCmdMs;
    const bool     snapBleConn   = bleConnected;
    const bool     snapTestAct   = serialTestActive;
    portEXIT_CRITICAL(&cmdMux);

    uint8_t flags  = 0;
    uint8_t flags2 = 0;
    if (frontTofAvailable)      flags  |= FLAG_FRONT_TOF_OK;
    if (rearTofAvailable)       flags  |= FLAG_REAR_TOF_OK;
    if (cliffFrontAvailable)    flags2 |= FLAG2_CLIFF_FRONT_OK;
    if (cliffRearAvailable)     flags2 |= FLAG2_CLIFF_REAR_OK;

    int effTargetL = 0;
    int effTargetR = 0;

    if (snapTestAct) {
      if (static_cast<int32_t>(now - serialTestUntil) < 0) {
        effTargetL = snapTargetL;
        effTargetR = snapTargetR;
      } else {
        portENTER_CRITICAL(&cmdMux);
        serialTestActive = false;
        targetLeftPct = 0;
        targetRightPct = 0;
        portEXIT_CRITICAL(&cmdMux);
      }
    } else if (!snapBleConn || (now - snapLastCmdMs > BLE_WATCHDOG_MS)) {
      flags |= FLAG_WATCHDOG_STOP;
    } else if (snapCmdFlags & CMD_FLAG_ESTOP) {
      flags |= FLAG_ESTOP_ACTIVE;
    } else {
      effTargetL = snapTargetL;
      effTargetR = snapTargetR;
    }

    // 衝突ガード（直進/後退成分に対してブロック、その場旋回は許可）
    const bool bypassTof = (snapCmdFlags & CMD_FLAG_BYPASS_TOF) != 0;
    const int  linearSum = effTargetL + effTargetR;
    if (!bypassTof) {
      if (linearSum > 0 && frontDistMm < OBSTACLE_STOP_MM) {
        effTargetL = 0;
        effTargetR = 0;
        flags |= FLAG_FRONT_BLOCKED;
      } else if (linearSum < 0 && rearDistMm < OBSTACLE_STOP_MM) {
        effTargetL = 0;
        effTargetR = 0;
        flags |= FLAG_REAR_BLOCKED;
      }
    }

    // 玄関段差（崖）ガード：BYPASS_TOF でも絶対にバイパス不可・即ゼロ停止
    const bool cliffFrontTriggered =
        cliffFrontAvailable && (cliffFrontDistMm > CLIFF_STOP_MM);
    const bool cliffRearTriggered =
        cliffRearAvailable && (cliffRearDistMm > CLIFF_STOP_MM);
    bool cliffStoppedNow = false;
    if (cliffFrontTriggered) {
      flags |= FLAG_CLIFF_FRONT;
      if (linearSum > 0) {
        effTargetL = 0;
        effTargetR = 0;
        cliffStoppedNow = true;
      }
    }
    if (cliffRearTriggered) {
      flags |= FLAG_CLIFF_REAR;
      if (linearSum < 0) {
        effTargetL = 0;
        effTargetR = 0;
        cliffStoppedNow = true;
      }
    }

    safetyFlags  = flags;
    safetyFlags2 = flags2;

    if ((flags & FLAG_ESTOP_ACTIVE) != 0) {
      hardStopMotors();
    } else if (cliffStoppedNow) {
      currentLeftPct  = 0;
      currentRightPct = 0;
      digitalWrite(PIN_STBY, LOW);
      applyMotorChannel(PIN_AIN1, PIN_AIN2, PIN_PWMA, LEDC_CH_LEFT, 0);
      applyMotorChannel(PIN_BIN1, PIN_BIN2, PIN_PWMB, LEDC_CH_RIGHT, 0);
    } else {
      currentLeftPct  = stepToward(currentLeftPct, effTargetL, RAMP_MAX_STEP);
      currentRightPct = stepToward(currentRightPct, effTargetR, RAMP_MAX_STEP);

      if (currentLeftPct == 0 && currentRightPct == 0) {
        digitalWrite(PIN_STBY, LOW);
      } else {
        digitalWrite(PIN_STBY, HIGH);
      }
      applyMotorChannel(PIN_AIN1, PIN_AIN2, PIN_PWMA, LEDC_CH_LEFT, currentLeftPct);
      applyMotorChannel(PIN_BIN1, PIN_BIN2, PIN_PWMB, LEDC_CH_RIGHT, currentRightPct);
    }
  }

  // 3. テレメトリ Notify (10Hz)
  static uint32_t lastTelemMs = 0;
  if (bleConnected && pTelemetryChar != nullptr && (now - lastTelemMs >= TELEM_INTERVAL_MS)) {
    lastTelemMs = now;
    uint8_t packet[8];
    uint16_t uptime100ms = static_cast<uint16_t>((now / 100) & 0xFFFF);
    packet[0] = static_cast<uint8_t>(frontDistMm & 0xFF);
    packet[1] = static_cast<uint8_t>((frontDistMm >> 8) & 0xFF);
    packet[2] = static_cast<uint8_t>(rearDistMm & 0xFF);
    packet[3] = static_cast<uint8_t>((rearDistMm >> 8) & 0xFF);
    packet[4] = safetyFlags;
    packet[5] = safetyFlags2;
    packet[6] = static_cast<uint8_t>(uptime100ms & 0xFF);
    packet[7] = static_cast<uint8_t>((uptime100ms >> 8) & 0xFF);
    pTelemetryChar->setValue(packet, sizeof(packet));
    pTelemetryChar->notify();
  }

  // 4. ステータス LED 更新
  if (safetyFlags & (FLAG_FRONT_BLOCKED | FLAG_REAR_BLOCKED | FLAG_ESTOP_ACTIVE |
                     FLAG_CLIFF_FRONT | FLAG_CLIFF_REAR)) {
    digitalWrite(PIN_STATUS_LED, ((now / 120) % 2) == 0 ? HIGH : LOW);
  } else if (bleConnected) {
    digitalWrite(PIN_STATUS_LED, HIGH);
  } else {
    digitalWrite(PIN_STATUS_LED, ((now / 600) % 2) == 0 ? HIGH : LOW);
  }
}
