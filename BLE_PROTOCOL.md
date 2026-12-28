# Proposed SepsisGuard BLE v1

Unverified hardware contract. No BLE service was found in the original files. The original serial parser accepts USB text blocks at delimiter lines of five or more dashes or equals signs. README describes 115200 baud. The original temperature sketch contained two copies of a one-second TMP117/OLED sketch. The first copy is the basis of firmware/SepsisGuard. Original directories remain unchanged.

## Build for XIAO ESP32-C3

Use the Arduino ESP32 board support, XIAO ESP32C3 target, NimBLE-Arduino 2.x, Adafruit TMP117, GFX, SSD1306 and their dependencies. Create firmware/SepsisGuard/secrets.h containing a definition of WATCH_PASSKEY as a unique six-digit integer provisioned for that watch. Keep it private. Provide the wearer with the passkey out of band. Verify the pins and display address. Compile SepsisGuard.ino and validate on a spare board before considering any firmware replacement. The sample preserves the TMP117 reading, serial temperature and SSD1306 display. It does not include any missing MAX30102, MPU6050, warning, OLED menu or buzzer firmware. Do not flash over existing warning firmware. Port the telemetry adapter into that firmware when supplied. Never depend on phone acknowledgements to run watch alarms.

## GATT

- Advertise service c3ea0100-57a4-4a81-8959-889ce360c001.
- Authenticated, encrypted read c3ea0101-57a4-4a81-8959-889ce360c001 returns ASCII SG- and twelve uppercase hex characters.
- Notify c3ea0102-57a4-4a81-8959-889ce360c001 to authenticated encrypted peers only. OS bonding uses LE secure connections and passkey entry. Mobile remembers peripheral and serial per UID. Forget the binding and remove the OS bond before changing owner. Identity checks rely on the peripheral actually enforcing security. Production needs independent hardware provisioning review.
- Newline-delimited UTF-8 JSON objects, up to 2048 bytes each. Fragments may be as short as one byte. Companion uses 20-byte chunks. Discard a malformed or oversized line through its newline. Require v=1, boot (8–40 alphanumeric, underscore or hyphen characters, fresh each boot), seq (unsigned 32-bit, increasing within boot). Change boot before wrap. Mobile creates a UUID for each connection, skips duplicates, counts gaps and retries remembered devices after 1, 2, 4, 8, 16 and 32 seconds.
- capture is optional UTC epoch milliseconds from a synchronized watch clock. Leave absent if unsupported. received, saved, cloud and desktop timestamps are distinct. The latter two represent actual receipt confirmation. Null means pending for delivery columns. Internal -1 means not scheduled. A 30-second freshness window and 60-second alert replay cutoff are transport policies only.

## Optional fields

| Serial field or extension | Key | Meaning |
| --- | --- | --- |
| Temperature | temp | TMP117 sensor °C |
| Heart Rate | hr | BPM, omit when -- |
| IR Signal, RED Signal | ir, red | raw counts |
| Accel X/Y/Z | ax, ay, az | m/s² |
| Gyro X/Y/Z | gx, gy, gz | rad/s |
| Angle | angle | degrees |
| Voltage, Charge | voltage, battery | V, estimated percent |
| TMP117, MAX30102, MPU6050 | tmp, max, mpu | OK, ERROR, NOT FOUND, MAX also accepts NO FINGER |
| ALERT, BUZZER | alert, buzzer | NORMAL or DANGER, ON or OFF |
| Extensions when supported | spo2, rr, position | percent, estimated breaths/min, explicit position |
| Other extensions | signal, lowBattery, firmware | good/poor, boolean, version string |

WARNING is an optional additional alert level. See lib/data/packet.dart for exact accepted ranges and position values. The USB parser does not establish a SpO2 algorithm, breathing rate, body orientation or BLE sampling contract. Missing values stay absent. A non-OK sensor flag suppresses associated values. No diagnosis or numeric warning threshold is calculated on the phone.
