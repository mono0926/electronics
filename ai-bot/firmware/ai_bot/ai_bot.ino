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
#include <Preferences.h>
#include <Adafruit_VL53L0X.h>
#include <esp_random.h>
#include <esp_task_wdt.h>
#include <mbedtls/sha256.h>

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
// BLE GATT UUID 定義 (ai-bot/docs/architecture.md と完全一致 — 独自 UUID)
// ============================================================================
static const char* DEVICE_NAME       = "AI-Bot-ESP32";
static const char* SERVICE_UUID      = "a1b07001-5e4d-4c3b-9a2f-10a1b0700001";
static const char* CHAR_CMD_UUID     = "a1b07002-5e4d-4c3b-9a2f-10a1b0700001";
static const char* CHAR_TELEM_UUID   = "a1b07003-5e4d-4c3b-9a2f-10a1b0700001";
static const char* CHAR_AUTH_UUID    = "a1b07004-5e4d-4c3b-9a2f-10a1b0700001";
static const char* CHAR_CALIB_UUID   = "a1b07005-5e4d-4c3b-9a2f-10a1b0700001";

// アプリ層 BLE 認証 PIN（公開リポのため初期値は汎用値。シリアル p<新PIN> で NVS へ変更可）
#ifndef AI_BOT_DEFAULT_BLE_PIN
#define AI_BOT_DEFAULT_BLE_PIN "202612"
#endif
constexpr size_t   AUTH_NONCE_LEN    = 8;
constexpr size_t   AUTH_RESPONSE_LEN = 8;
constexpr uint8_t  AUTH_MAX_FAILURES = 3;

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
constexpr uint32_t TOF_STALE_MS         = 400;  // ToF 未更新・I2C固着検知タイムアウト (ms)
constexpr uint32_t SHORT_BRAKE_MS       = 150;  // 崖・ESTOP時の短絡ブレーキ保持時間 (ms)
constexpr uint32_t WDT_TIMEOUT_SEC      = 3;    // ESP32 タスクウォッチドッグ (秒)
constexpr uint32_t TELEM_INTERVAL_MS    = 100;  // Notify 周期 (10Hz)
constexpr uint16_t OBSTACLE_STOP_MM     = 150;  // 衝突ガード距離 (mm)
constexpr uint16_t CLIFF_STOP_MM        = 90;   // 玄関段差ガード初期値 (mm: NVS 校正値で上書き可)
constexpr uint16_t CLIFF_STOP_MIN_MM    = 45;
constexpr uint16_t CLIFF_STOP_MAX_MM    = 220;
constexpr int16_t  TOF_OFFSET_MIN_MM    = -100;
constexpr int16_t  TOF_OFFSET_MAX_MM    = 100;
constexpr uint16_t TOF_INVALID_MM       = 0xFFFF;
constexpr int      DEGRADED_MAX_PCT     = 40;   // センサー欠落時の安全デグレード上限速度 (%)

// キャリブレーション特性プロトコル (10 Bytes, Little Endian)
constexpr uint8_t  CALIB_MAGIC          = 0xC1;
constexpr size_t   CALIB_PAYLOAD_LEN    = 10;
constexpr uint8_t  CALIB_FLAG_SAVE      = (1 << 0);
constexpr uint8_t  CALIB_FLAG_RESET     = (1 << 1);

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
constexpr uint8_t FLAG2_DEGRADED_SPEED = (1 << 2); // いずれかのToF未接続で安全低速制限中
constexpr uint8_t FLAG2_TOF_STALE_ERR  = (1 << 3); // 初期化済みToFのI2C固着/エラー検知
constexpr uint8_t FLAG2_AUTH_REQUIRED  = (1 << 4); // BLE アプリ層チャレンジ認証待ち

// コマンド flags ビット定義
constexpr uint8_t CMD_FLAG_ESTOP       = (1 << 0);
constexpr uint8_t CMD_FLAG_BYPASS_TOF  = (1 << 1);

enum class TofReadResult : uint8_t {
  kNotReady = 0,
  kValid,
  kOutOfRange,
  kError,
};

struct TofSensorState {
  bool     available   = false;
  bool     healthy     = false;
  uint16_t distMm      = TOF_INVALID_MM;
  uint32_t lastOkMs    = 0;
};

// Arduino .ino 自動プロトタイプ巻き上げ対策の明示宣言
void initSingleToF(
    const char* label,
    int xshutPin,
    uint8_t targetAddr,
    Adafruit_VL53L0X& sensor,
    TofSensorState& st);
TofReadResult readSingleToF(Adafruit_VL53L0X& sensor, uint16_t& outMm);
void pollSingleToF(
    Adafruit_VL53L0X& sensor,
    TofSensorState& st,
    uint32_t now,
    int16_t offsetMm = 0);

// ============================================================================
// グローバル状態
// ============================================================================
Adafruit_VL53L0X loxFront;
Adafruit_VL53L0X loxRear;
Adafruit_VL53L0X loxCliffFront;
Adafruit_VL53L0X loxCliffRear;

TofSensorState frontTof;
TofSensorState rearTof;
TofSensorState cliffFrontTof;
TofSensorState cliffRearTof;

volatile int8_t   targetLeftPct    = 0;
volatile int8_t   targetRightPct   = 0;
volatile uint8_t  cmdFlags         = 0;
volatile uint32_t lastCmdMs        = 0;
volatile bool     bleConnected     = false;
volatile bool     bleAuthenticated = false;
volatile bool     estopRequested   = false;

uint8_t  authNonce[AUTH_NONCE_LEN] = {0};
uint8_t  authFailCount             = 0;
String   activeBlePin              = AI_BOT_DEFAULT_BLE_PIN;
Preferences authPrefs;
Preferences calibPrefs;

uint16_t cliffFrontStopMm = CLIFF_STOP_MM;
uint16_t cliffRearStopMm  = CLIFF_STOP_MM;
int16_t  frontOffsetMm    = 0;
int16_t  rearOffsetMm     = 0;
volatile bool calibSavePending = false;

int      currentLeftPct  = 0;
int      currentRightPct = 0;
uint32_t brakeUntilMs    = 0; // >0 かつ now < brakeUntilMs の間は短絡ブレーキを保持

uint8_t safetyFlags  = 0;
uint8_t safetyFlags2 = 0;

// BLE コールバック (Core 0) と loop() (Core 1) 間の同期用
portMUX_TYPE cmdMux = portMUX_INITIALIZER_UNLOCKED;

// シリアル単体デバッグ用モード
volatile bool serialTestActive = false;
uint32_t      serialTestUntil  = 0;

BLEServer*         pBleServer     = nullptr;
BLECharacteristic* pTelemetryChar = nullptr;
BLECharacteristic* pAuthChar      = nullptr;
BLECharacteristic* pCalibChar     = nullptr;

void computeAuthDigest(const uint8_t nonce[AUTH_NONCE_LEN], const String& pin, uint8_t out32[32]) {
  const size_t pinLen = pin.length();
  const size_t totalLen = AUTH_NONCE_LEN + pinLen;
  uint8_t buf[AUTH_NONCE_LEN + 32];
  const size_t copyPinLen = (pinLen > 32) ? 32 : pinLen;
  memcpy(buf, nonce, AUTH_NONCE_LEN);
  memcpy(buf + AUTH_NONCE_LEN, pin.c_str(), copyPinLen);
  const size_t effectiveLen = AUTH_NONCE_LEN + copyPinLen;
  (void)totalLen;
#if defined(ESP_ARDUINO_VERSION_MAJOR) && (ESP_ARDUINO_VERSION_MAJOR >= 3)
  mbedtls_sha256(buf, effectiveLen, out32, 0);
#else
  mbedtls_sha256_ret(buf, effectiveLen, out32, 0);
#endif
}

void refreshAuthChallenge() {
  esp_fill_random(authNonce, AUTH_NONCE_LEN);
  authFailCount = 0;
  if (pAuthChar != nullptr) {
    pAuthChar->setValue(authNonce, AUTH_NONCE_LEN);
  }
}

void encodeCalibPayload(uint8_t out[CALIB_PAYLOAD_LEN]) {
  portENTER_CRITICAL(&cmdMux);
  const uint16_t cf = cliffFrontStopMm;
  const uint16_t cr = cliffRearStopMm;
  const int16_t  fo = frontOffsetMm;
  const int16_t  ro = rearOffsetMm;
  portEXIT_CRITICAL(&cmdMux);

  out[0] = CALIB_MAGIC;
  out[1] = 0x00;
  out[2] = static_cast<uint8_t>(cf & 0xFF);
  out[3] = static_cast<uint8_t>((cf >> 8) & 0xFF);
  out[4] = static_cast<uint8_t>(cr & 0xFF);
  out[5] = static_cast<uint8_t>((cr >> 8) & 0xFF);
  const uint16_t ufo = static_cast<uint16_t>(fo);
  const uint16_t uro = static_cast<uint16_t>(ro);
  out[6] = static_cast<uint8_t>(ufo & 0xFF);
  out[7] = static_cast<uint8_t>((ufo >> 8) & 0xFF);
  out[8] = static_cast<uint8_t>(uro & 0xFF);
  out[9] = static_cast<uint8_t>((uro >> 8) & 0xFF);
}

void refreshCalibCharacteristic() {
  if (pCalibChar == nullptr) {
    return;
  }
  uint8_t buf[CALIB_PAYLOAD_LEN];
  encodeCalibPayload(buf);
  pCalibChar->setValue(buf, CALIB_PAYLOAD_LEN);
}

void persistCalibrationToNvs() {
  portENTER_CRITICAL(&cmdMux);
  const uint16_t cf = cliffFrontStopMm;
  const uint16_t cr = cliffRearStopMm;
  const int16_t  fo = frontOffsetMm;
  const int16_t  ro = rearOffsetMm;
  portEXIT_CRITICAL(&cmdMux);

  calibPrefs.putUShort("cf_stop", cf);
  calibPrefs.putUShort("cr_stop", cr);
  calibPrefs.putShort("f_off", fo);
  calibPrefs.putShort("r_off", ro);
  refreshCalibCharacteristic();
  Serial.printf(
      "[CALIB] Saved NVS: CliffF=%umm CliffR=%umm OffF=%dmm OffR=%dmm\n",
      cf, cr, fo, ro);
}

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

// TB6612FNG 短絡ブレーキ (IN1=IN2=HIGH, STBY=HIGH) で急制動する
void engageShortBrake(uint32_t now) {
  currentLeftPct  = 0;
  currentRightPct = 0;
  digitalWrite(PIN_AIN1, HIGH);
  digitalWrite(PIN_AIN2, HIGH);
  digitalWrite(PIN_BIN1, HIGH);
  digitalWrite(PIN_BIN2, HIGH);
  writePwmPin(PIN_PWMA, LEDC_CH_LEFT, 0);
  writePwmPin(PIN_PWMB, LEDC_CH_RIGHT, 0);
  digitalWrite(PIN_STBY, HIGH);
  brakeUntilMs = now + SHORT_BRAKE_MS;
  if (brakeUntilMs == 0) {
    brakeUntilMs = 1; // 0 は未ブレーキ哨兵値のため回避
  }
}

void releaseMotorsToStandby() {
  brakeUntilMs    = 0;
  currentLeftPct  = 0;
  currentRightPct = 0;
  applyMotorChannel(PIN_AIN1, PIN_AIN2, PIN_PWMA, LEDC_CH_LEFT, 0);
  applyMotorChannel(PIN_BIN1, PIN_BIN2, PIN_PWMB, LEDC_CH_RIGHT, 0);
  digitalWrite(PIN_STBY, LOW);
}

void hardStopMotors(bool useShortBrake = true) {
  const uint32_t now = millis();
  const bool wasMoving = (currentLeftPct != 0 || currentRightPct != 0);
  const bool brakeActive =
      (brakeUntilMs != 0 && static_cast<int32_t>(now - brakeUntilMs) < 0);
  portENTER_CRITICAL(&cmdMux);
  targetLeftPct   = 0;
  targetRightPct  = 0;
  estopRequested  = false;
  portEXIT_CRITICAL(&cmdMux);
  if (useShortBrake && wasMoving) {
    engageShortBrake(now);
  } else if (useShortBrake && brakeActive) {
    // 既に 150ms 短絡ブレーキ保持中（ESTOP ビット継続時の即時解除を防止）
  } else {
    releaseMotorsToStandby();
  }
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
    bleConnected     = true;
    bleAuthenticated = false;
    targetLeftPct    = 0;
    targetRightPct   = 0;
    cmdFlags         = 0;
    lastCmdMs        = millis();
    estopRequested   = false;
    portEXIT_CRITICAL(&cmdMux);
    refreshAuthChallenge();
    Serial.println("[BLE] Connected (awaiting challenge-response auth)");
  }

  void onDisconnect(BLEServer* pServer) override {
    portENTER_CRITICAL(&cmdMux);
    bleConnected     = false;
    bleAuthenticated = false;
    targetLeftPct    = 0;
    targetRightPct   = 0;
    estopRequested   = true;
    portEXIT_CRITICAL(&cmdMux);
    Serial.println("[BLE] Disconnected -> Stopping motors, restarting advertising");
    pServer->getAdvertising()->start();
  }
};

class AuthCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    auto val = pCharacteristic->getValue();
    if (val.length() != AUTH_RESPONSE_LEN) {
      uint8_t failByte = 0x00;
      pCharacteristic->setValue(&failByte, 1);
      Serial.println("[BLE Auth] Invalid response length");
      return;
    }
    const uint8_t* data = reinterpret_cast<const uint8_t*>(val.c_str());
    uint8_t expected[32];
    computeAuthDigest(authNonce, activeBlePin, expected);

    // 定数時間比較でタイミング漏洩を防止
    uint8_t diff = 0;
    for (size_t i = 0; i < AUTH_RESPONSE_LEN; ++i) {
      diff |= (data[i] ^ expected[i]);
    }

    if (diff == 0) {
      portENTER_CRITICAL(&cmdMux);
      bleAuthenticated = true;
      lastCmdMs        = millis();
      portEXIT_CRITICAL(&cmdMux);
      authFailCount = 0;
      uint8_t okByte = 0x01;
      pCharacteristic->setValue(&okByte, 1);
      Serial.println("[BLE Auth] Authenticated OK");
    } else {
      authFailCount++;
      uint8_t failByte = 0x00;
      pCharacteristic->setValue(&failByte, 1);
      Serial.printf("[BLE Auth] Failed (%u/%u)\n", authFailCount, AUTH_MAX_FAILURES);
      if (authFailCount >= AUTH_MAX_FAILURES && pBleServer != nullptr) {
        Serial.println("[BLE Auth] Too many failures -> Disconnecting");
        pBleServer->disconnect(pBleServer->getConnId());
      }
    }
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

    // 未認証時は緊急停止 (ESTOP) のみ受理し、駆動指令・BYPASS_TOF は完全に拒否する
    if (!bleAuthenticated) {
      if (flags & CMD_FLAG_ESTOP) {
        portENTER_CRITICAL(&cmdMux);
        targetLeftPct  = 0;
        targetRightPct = 0;
        cmdFlags       = CMD_FLAG_ESTOP;
        estopRequested = true;
        portEXIT_CRITICAL(&cmdMux);
      }
      return;
    }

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

class CalibCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    if (!bleAuthenticated) {
      Serial.println("[CALIB] Rejected write (unauthenticated)");
      return;
    }
    auto val = pCharacteristic->getValue();
    if (val.length() < CALIB_PAYLOAD_LEN) {
      Serial.println("[CALIB] Rejected write (invalid length)");
      return;
    }
    const uint8_t* data = reinterpret_cast<const uint8_t*>(val.c_str());
    if (data[0] != CALIB_MAGIC) {
      Serial.println("[CALIB] Rejected write (invalid magic)");
      return;
    }
    const uint8_t flags = data[1];
    if (flags & CALIB_FLAG_RESET) {
      portENTER_CRITICAL(&cmdMux);
      cliffFrontStopMm = CLIFF_STOP_MM;
      cliffRearStopMm  = CLIFF_STOP_MM;
      frontOffsetMm    = 0;
      rearOffsetMm     = 0;
      calibSavePending = true;
      portEXIT_CRITICAL(&cmdMux);
      refreshCalibCharacteristic();
      Serial.println("[CALIB] Reset requested via BLE");
      return;
    }

    const uint16_t rawCf = static_cast<uint16_t>(data[2]) |
                           (static_cast<uint16_t>(data[3]) << 8);
    const uint16_t rawCr = static_cast<uint16_t>(data[4]) |
                           (static_cast<uint16_t>(data[5]) << 8);
    const int16_t rawFo = static_cast<int16_t>(
        static_cast<uint16_t>(data[6]) |
        (static_cast<uint16_t>(data[7]) << 8));
    const int16_t rawRo = static_cast<int16_t>(
        static_cast<uint16_t>(data[8]) |
        (static_cast<uint16_t>(data[9]) << 8));

    portENTER_CRITICAL(&cmdMux);
    if (rawCf != 0) {
      cliffFrontStopMm = constrain(rawCf, CLIFF_STOP_MIN_MM, CLIFF_STOP_MAX_MM);
    }
    if (rawCr != 0) {
      cliffRearStopMm = constrain(rawCr, CLIFF_STOP_MIN_MM, CLIFF_STOP_MAX_MM);
    }
    frontOffsetMm = constrain(rawFo, TOF_OFFSET_MIN_MM, TOF_OFFSET_MAX_MM);
    rearOffsetMm  = constrain(rawRo, TOF_OFFSET_MIN_MM, TOF_OFFSET_MAX_MM);
    if (flags & CALIB_FLAG_SAVE) {
      calibSavePending = true;
    }
    portEXIT_CRITICAL(&cmdMux);
    refreshCalibCharacteristic();
  }
};

// ============================================================================
// ToF センサー (VL53L0X × 4: 水平前後 + 下向き前後) 初期化＆非ブロッキング読取
// ============================================================================
void initSingleToF(
    const char* label,
    int xshutPin,
    uint8_t targetAddr,
    Adafruit_VL53L0X& sensor,
    TofSensorState& st) {
  digitalWrite(xshutPin, HIGH);
  delay(20);
  if (sensor.begin(targetAddr, false, &Wire)) {
    st.available = true;
    st.healthy   = true;
    st.distMm    = TOF_INVALID_MM;
    st.lastOkMs  = millis();
    sensor.startRangeContinuous(TOF_READ_INTERVAL_MS);
    Serial.printf("[ToF] %s VL53L0X OK (0x%02X)\n", label, targetAddr);
  } else {
    // 失敗時は XSHUT を LOW に戻し、0x29 残留による後続センサーとの競合を防止
    digitalWrite(xshutPin, LOW);
    st.available = false;
    st.healthy   = false;
    st.distMm    = TOF_INVALID_MM;
    Serial.printf("[ToF] %s VL53L0X NOT FOUND (XSHUT held LOW)\n", label);
  }
}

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

  initSingleToF("Front",      PIN_XSHUT_FRONT,       ADDR_VL53_FRONT,       loxFront,      frontTof);
  initSingleToF("Rear",       PIN_XSHUT_REAR,        ADDR_VL53_REAR,        loxRear,       rearTof);
  initSingleToF("CliffFront", PIN_XSHUT_CLIFF_FRONT, ADDR_VL53_CLIFF_FRONT, loxCliffFront, cliffFrontTof);
  initSingleToF("CliffRear",  PIN_XSHUT_CLIFF_REAR,  ADDR_VL53_CLIFF_REAR,  loxCliffRear,  cliffRearTof);
}

TofReadResult readSingleToF(Adafruit_VL53L0X& sensor, uint16_t& outMm) {
  if (!sensor.isRangeComplete()) {
    return TofReadResult::kNotReady;
  }
  if (sensor.Status != VL53L0X_ERROR_NONE) {
    return TofReadResult::kError;
  }
  // 連続測距用の非ブロッキング読取 (readRangeResult) を使用
  const uint16_t mm = sensor.readRangeResult();
  if (sensor.Status != VL53L0X_ERROR_NONE) {
    return TofReadResult::kError;
  }
  const uint8_t rangeStatus = sensor.readRangeStatus();
  if (rangeStatus == 4 || mm == 0 || mm > 2000 || mm == TOF_INVALID_MM) {
    outMm = TOF_INVALID_MM; // 正常測距かつ 2m 超の開放空間 / 段差
    return TofReadResult::kOutOfRange;
  }
  outMm = mm;
  return TofReadResult::kValid;
}

void pollSingleToF(
    Adafruit_VL53L0X& sensor,
    TofSensorState& st,
    uint32_t now,
    int16_t offsetMm) {
  if (!st.available) {
    st.healthy = false;
    st.distMm  = TOF_INVALID_MM;
    return;
  }
  uint16_t d = TOF_INVALID_MM;
  const TofReadResult res = readSingleToF(sensor, d);
  switch (res) {
    case TofReadResult::kValid: {
      const int32_t adj = static_cast<int32_t>(d) + static_cast<int32_t>(offsetMm);
      st.distMm   = static_cast<uint16_t>(constrain(adj, 1, 2000));
      st.lastOkMs = now;
      st.healthy  = true;
      break;
    }
    case TofReadResult::kOutOfRange:
      st.distMm   = TOF_INVALID_MM;
      st.lastOkMs = now;
      st.healthy  = true;
      break;
    case TofReadResult::kError:
      st.healthy = false;
      st.distMm  = TOF_INVALID_MM;
      break;
    case TofReadResult::kNotReady:
      // 計測未完了が TOF_STALE_MS 以上続いたら I2C 固着/凍結とみなし異常扱い
      if (now - st.lastOkMs > TOF_STALE_MS) {
        st.healthy = false;
        st.distMm  = TOF_INVALID_MM;
      }
      break;
  }
}

void updateToFSensors(uint32_t now) {
  portENTER_CRITICAL(&cmdMux);
  const int16_t snapFrontOff = frontOffsetMm;
  const int16_t snapRearOff  = rearOffsetMm;
  portEXIT_CRITICAL(&cmdMux);

  pollSingleToF(loxFront,      frontTof,      now, snapFrontOff);
  pollSingleToF(loxRear,       rearTof,       now, snapRearOff);
  pollSingleToF(loxCliffFront, cliffFrontTof, now, 0);
  pollSingleToF(loxCliffRear,  cliffRearTof,  now, 0);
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
      case 'p': { // BLE PIN 変更 (例: p654321)
        String newPin = Serial.readStringUntil('\n');
        newPin.trim();
        if (newPin.length() >= 4 && newPin.length() <= 16) {
          activeBlePin = newPin;
          authPrefs.putString("pin", activeBlePin);
          Serial.println("[AUTH] BLE PIN updated and saved to NVS");
        } else {
          Serial.println("[AUTH] Usage: p<4..16 chars> (e.g. p202612)");
        }
        break;
      }
      case 'c': { // キャリブレーション値表示
        portENTER_CRITICAL(&cmdMux);
        const uint16_t cf = cliffFrontStopMm;
        const uint16_t cr = cliffRearStopMm;
        const int16_t  fo = frontOffsetMm;
        const int16_t  ro = rearOffsetMm;
        portEXIT_CRITICAL(&cmdMux);
        Serial.printf(
            "[CALIB] CliffF=%umm CliffR=%umm OffF=%dmm OffR=%dmm\n",
            cf, cr, fo, ro);
        break;
      }
      case 'C': // キャリブレーション初期化
        portENTER_CRITICAL(&cmdMux);
        cliffFrontStopMm = CLIFF_STOP_MM;
        cliffRearStopMm  = CLIFF_STOP_MM;
        frontOffsetMm    = 0;
        rearOffsetMm     = 0;
        portEXIT_CRITICAL(&cmdMux);
        persistCalibrationToNvs();
        break;
      case 't': // ToF & 状態表示
        Serial.printf(
            "[STATUS] BLE=%d Auth=%d Front=%umm(ok=%d) Rear=%umm(ok=%d) "
            "CliffF=%umm(ok=%d) CliffR=%umm(ok=%d) "
            "L=%d R=%d Flags=0x%02X Flags2=0x%02X\n",
            bleConnected ? 1 : 0, bleAuthenticated ? 1 : 0,
            frontTof.distMm, frontTof.healthy ? 1 : 0,
            rearTof.distMm, rearTof.healthy ? 1 : 0,
            cliffFrontTof.distMm, cliffFrontTof.healthy ? 1 : 0,
            cliffRearTof.distMm, cliffRearTof.healthy ? 1 : 0,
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
  hardStopMotors(false);

  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  Wire.setClock(400000);
  Wire.setTimeOut(50); // I2C バス固着による loop ハング防止
  initToFSensors();

  // ESP32 タスクウォッチドッグ (TWDT) 有効化 (Core 2.x / 3.x 両対応)
#if defined(ESP_ARDUINO_VERSION_MAJOR) && (ESP_ARDUINO_VERSION_MAJOR >= 3)
  esp_task_wdt_config_t wdtCfg = {
      .timeout_ms = WDT_TIMEOUT_SEC * 1000,
      .idle_core_mask = 0,
      .trigger_panic = true,
  };
  esp_err_t wdtErr = esp_task_wdt_reconfigure(&wdtCfg);
  if (wdtErr == ESP_ERR_INVALID_STATE) {
    esp_task_wdt_init(&wdtCfg);
  }
  esp_task_wdt_add(NULL);
#else
  esp_task_wdt_init(WDT_TIMEOUT_SEC, true);
  esp_task_wdt_add(NULL);
#endif

  // NVS から BLE 認証 PIN を読込（未設定時は初期値 AI_BOT_DEFAULT_BLE_PIN）
  authPrefs.begin("ai-bot-auth", false);
  String savedPin = authPrefs.getString("pin", AI_BOT_DEFAULT_BLE_PIN);
  if (savedPin.length() >= 4 && savedPin.length() <= 16) {
    activeBlePin = savedPin;
  }

  // NVS からセンサーキャリブレーション値を読込
  calibPrefs.begin("ai-bot-cal", false);
  cliffFrontStopMm = constrain(
      calibPrefs.getUShort("cf_stop", CLIFF_STOP_MM),
      CLIFF_STOP_MIN_MM,
      CLIFF_STOP_MAX_MM);
  cliffRearStopMm = constrain(
      calibPrefs.getUShort("cr_stop", CLIFF_STOP_MM),
      CLIFF_STOP_MIN_MM,
      CLIFF_STOP_MAX_MM);
  frontOffsetMm = constrain(
      calibPrefs.getShort("f_off", 0),
      TOF_OFFSET_MIN_MM,
      TOF_OFFSET_MAX_MM);
  rearOffsetMm = constrain(
      calibPrefs.getShort("r_off", 0),
      TOF_OFFSET_MIN_MM,
      TOF_OFFSET_MAX_MM);
  Serial.printf(
      "[CALIB] Loaded NVS: CliffF=%umm CliffR=%umm OffF=%dmm OffR=%dmm\n",
      cliffFrontStopMm, cliffRearStopMm, frontOffsetMm, rearOffsetMm);

  BLEDevice::init(DEVICE_NAME);
  pBleServer = BLEDevice::createServer();
  pBleServer->setCallbacks(new BotServerCallbacks());

  BLEService* pService = pBleServer->createService(SERVICE_UUID);
  BLECharacteristic* pCmdChar = pService->createCharacteristic(
      CHAR_CMD_UUID,
      BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  pCmdChar->setCallbacks(new CommandCallbacks());

  pTelemetryChar = pService->createCharacteristic(
      CHAR_TELEM_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  pTelemetryChar->addDescriptor(new BLE2902());

  pAuthChar = pService->createCharacteristic(
      CHAR_AUTH_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE);
  pAuthChar->setCallbacks(new AuthCallbacks());
  refreshAuthChallenge();

  pCalibChar = pService->createCharacteristic(
      CHAR_CALIB_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE);
  pCalibChar->setCallbacks(new CalibCallbacks());
  refreshCalibCharacteristic();

  pService->start();
  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->start();

  Serial.println("[BLE] Advertising as AI-Bot-ESP32 (Challenge-Response Auth enabled)");
  Serial.println("Serial test keys: f=forward, b=back, l=left, r=right, s=stop, t=status, p<PIN>=set PIN");
}

void loop() {
  esp_task_wdt_reset();
  const uint32_t now = millis();

  // 緊急停止・切断要求は Core 1 の loop 先頭で最優先実行
  bool doEstop = false;
  portENTER_CRITICAL(&cmdMux);
  doEstop = estopRequested;
  portEXIT_CRITICAL(&cmdMux);
  if (doEstop) {
    hardStopMotors(true);
  }

  handleSerialCommands();

  bool doSaveCalib = false;
  portENTER_CRITICAL(&cmdMux);
  if (calibSavePending) {
    doSaveCalib = true;
    calibSavePending = false;
  }
  portEXIT_CRITICAL(&cmdMux);
  if (doSaveCalib) {
    persistCalibrationToNvs();
  }

  // 1. ToF 読取
  static uint32_t lastTofMs = 0;
  if (now - lastTofMs >= TOF_READ_INTERVAL_MS) {
    lastTofMs = now;
    updateToFSensors(now);
  }

  // 2. 制御ループ（20ms 周期: ウォッチドッグ + 衝突/段差ガード + 短絡ブレーキ + ソフトスタート）
  static uint32_t lastRampMs = 0;
  if (now - lastRampMs >= RAMP_INTERVAL_MS) {
    lastRampMs = now;

    // BLE タスクからの指令値をアトミックにスナップショット
    portENTER_CRITICAL(&cmdMux);
    const int8_t   snapTargetL        = targetLeftPct;
    const int8_t   snapTargetR        = targetRightPct;
    const uint8_t  snapCmdFlags       = cmdFlags;
    const uint32_t snapLastCmdMs      = lastCmdMs;
    const bool     snapBleConn        = bleConnected;
    const bool     snapBleAuth        = bleAuthenticated;
    const bool     snapTestAct        = serialTestActive;
    const uint16_t snapCliffFrontStop = cliffFrontStopMm;
    const uint16_t snapCliffRearStop  = cliffRearStopMm;
    portEXIT_CRITICAL(&cmdMux);

    const bool anyMissingSensor =
        !frontTof.available || !rearTof.available ||
        !cliffFrontTof.available || !cliffRearTof.available;
    const bool anyStaleError =
        (frontTof.available && !frontTof.healthy) ||
        (rearTof.available && !rearTof.healthy) ||
        (cliffFrontTof.available && !cliffFrontTof.healthy) ||
        (cliffRearTof.available && !cliffRearTof.healthy);

    uint8_t flags  = 0;
    uint8_t flags2 = 0;
    if (frontTof.healthy)      flags  |= FLAG_FRONT_TOF_OK;
    if (rearTof.healthy)       flags  |= FLAG_REAR_TOF_OK;
    if (cliffFrontTof.healthy) flags2 |= FLAG2_CLIFF_FRONT_OK;
    if (cliffRearTof.healthy)  flags2 |= FLAG2_CLIFF_REAR_OK;
    if (anyMissingSensor)      flags2 |= FLAG2_DEGRADED_SPEED;
    if (anyStaleError)         flags2 |= FLAG2_TOF_STALE_ERR;
    if (snapBleConn && !snapBleAuth) flags2 |= FLAG2_AUTH_REQUIRED;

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
    } else if (!snapBleConn || !snapBleAuth || (now - snapLastCmdMs > BLE_WATCHDOG_MS)) {
      flags |= FLAG_WATCHDOG_STOP;
    } else if (snapCmdFlags & CMD_FLAG_ESTOP) {
      flags |= FLAG_ESTOP_ACTIVE;
    } else {
      effTargetL = snapTargetL;
      effTargetR = snapTargetR;
    }

    // いずれかの ToF センサー欠落時は安全デグレード運転（最高速度を DEGRADED_MAX_PCT へ制限）
    if (anyMissingSensor) {
      effTargetL = constrain(effTargetL, -DEGRADED_MAX_PCT, DEGRADED_MAX_PCT);
      effTargetR = constrain(effTargetR, -DEGRADED_MAX_PCT, DEGRADED_MAX_PCT);
    }

    // 目標指令と実運動方向の双方で並進方向を判定（前進減速中に後退指令が来ても安全側維持）
    const bool bypassTof    = (snapCmdFlags & CMD_FLAG_BYPASS_TOF) != 0;
    const int  targetLinear = effTargetL + effTargetR;
    const int  actualLinear = currentLeftPct + currentRightPct;
    const bool forwardMotion = (targetLinear > 0) || (actualLinear > 0);
    const bool rearMotion    = (targetLinear < 0) || (actualLinear < 0);

    // 水平衝突ガード（近接 < 150mm または初期化済みセンサーの凍結/エラーで fail-closed 停止）
    bool obstacleBrakeNow = false;
    const bool frontHazard =
        (frontTof.healthy && frontTof.distMm < OBSTACLE_STOP_MM) ||
        (frontTof.available && !frontTof.healthy);
    const bool rearHazard =
        (rearTof.healthy && rearTof.distMm < OBSTACLE_STOP_MM) ||
        (rearTof.available && !rearTof.healthy);
    if (!bypassTof) {
      if (forwardMotion && frontHazard) {
        effTargetL = 0;
        effTargetR = 0;
        flags |= FLAG_FRONT_BLOCKED;
        if (actualLinear > 0) {
          obstacleBrakeNow = true;
        }
      } else if (rearMotion && rearHazard) {
        effTargetL = 0;
        effTargetR = 0;
        flags |= FLAG_REAR_BLOCKED;
        if (actualLinear < 0) {
          obstacleBrakeNow = true;
        }
      }
    }

    // 玄関段差（崖）ガード：BYPASS_TOF でも絶対にバイパス不可・凍結エラーも即段差扱い
    const bool cliffFrontTriggered =
        cliffFrontTof.available &&
        (!cliffFrontTof.healthy || cliffFrontTof.distMm > snapCliffFrontStop);
    const bool cliffRearTriggered =
        cliffRearTof.available &&
        (!cliffRearTof.healthy || cliffRearTof.distMm > snapCliffRearStop);
    bool cliffBrakeNow = false;
    if (cliffFrontTriggered) {
      flags |= FLAG_CLIFF_FRONT;
      if (forwardMotion) {
        effTargetL = 0;
        effTargetR = 0;
        cliffBrakeNow = true;
      }
    }
    if (cliffRearTriggered) {
      flags |= FLAG_CLIFF_REAR;
      if (rearMotion) {
        effTargetL = 0;
        effTargetR = 0;
        cliffBrakeNow = true;
      }
    }

    safetyFlags  = flags;
    safetyFlags2 = flags2;

    if ((flags & FLAG_ESTOP_ACTIVE) != 0) {
      hardStopMotors(true);
    } else if (cliffBrakeNow || obstacleBrakeNow) {
      if (currentLeftPct != 0 || currentRightPct != 0) {
        engageShortBrake(now);
      } else if (brakeUntilMs != 0 && static_cast<int32_t>(now - brakeUntilMs) < 0) {
        // 短絡ブレーキ保持継続
      } else {
        releaseMotorsToStandby();
      }
    } else if (brakeUntilMs != 0 && static_cast<int32_t>(now - brakeUntilMs) < 0) {
      // 短絡ブレーキ残り時間（150ms 完了までは即時プラッギング／電流スパイク防止のため保持）
    } else {
      brakeUntilMs = 0;
      currentLeftPct  = stepToward(currentLeftPct, effTargetL, RAMP_MAX_STEP);
      currentRightPct = stepToward(currentRightPct, effTargetR, RAMP_MAX_STEP);

      if (currentLeftPct == 0 && currentRightPct == 0) {
        releaseMotorsToStandby();
      } else {
        digitalWrite(PIN_STBY, HIGH);
        applyMotorChannel(PIN_AIN1, PIN_AIN2, PIN_PWMA, LEDC_CH_LEFT, currentLeftPct);
        applyMotorChannel(PIN_BIN1, PIN_BIN2, PIN_PWMB, LEDC_CH_RIGHT, currentRightPct);
      }
    }
  }

  // 3. テレメトリ Notify (10Hz, 12 Bytes: Front/Rear + Flags + Uptime + CliffF/CliffR)
  static uint32_t lastTelemMs = 0;
  if (bleConnected && pTelemetryChar != nullptr && (now - lastTelemMs >= TELEM_INTERVAL_MS)) {
    lastTelemMs = now;
    uint8_t packet[12];
    uint16_t uptime100ms = static_cast<uint16_t>((now / 100) & 0xFFFF);
    packet[0]  = static_cast<uint8_t>(frontTof.distMm & 0xFF);
    packet[1]  = static_cast<uint8_t>((frontTof.distMm >> 8) & 0xFF);
    packet[2]  = static_cast<uint8_t>(rearTof.distMm & 0xFF);
    packet[3]  = static_cast<uint8_t>((rearTof.distMm >> 8) & 0xFF);
    packet[4]  = safetyFlags;
    packet[5]  = safetyFlags2;
    packet[6]  = static_cast<uint8_t>(uptime100ms & 0xFF);
    packet[7]  = static_cast<uint8_t>((uptime100ms >> 8) & 0xFF);
    packet[8]  = static_cast<uint8_t>(cliffFrontTof.distMm & 0xFF);
    packet[9]  = static_cast<uint8_t>((cliffFrontTof.distMm >> 8) & 0xFF);
    packet[10] = static_cast<uint8_t>(cliffRearTof.distMm & 0xFF);
    packet[11] = static_cast<uint8_t>((cliffRearTof.distMm >> 8) & 0xFF);
    pTelemetryChar->setValue(packet, sizeof(packet));
    pTelemetryChar->notify();
  }

  // 4. ステータス LED 更新
  if ((safetyFlags & (FLAG_FRONT_BLOCKED | FLAG_REAR_BLOCKED | FLAG_ESTOP_ACTIVE |
                      FLAG_CLIFF_FRONT | FLAG_CLIFF_REAR)) ||
      (safetyFlags2 & FLAG2_TOF_STALE_ERR)) {
    digitalWrite(PIN_STATUS_LED, ((now / 120) % 2) == 0 ? HIGH : LOW);
  } else if (bleConnected) {
    digitalWrite(PIN_STATUS_LED, HIGH);
  } else {
    digitalWrite(PIN_STATUS_LED, ((now / 600) % 2) == 0 ? HIGH : LOW);
  }
}
