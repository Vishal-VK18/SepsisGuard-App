#include <Wire.h>
#include "Telemetry.h"
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <Adafruit_TMP117.h>

#define SDA_PIN D4
#define SCL_PIN D5

#define SCREEN_WIDTH 128
#define SCREEN_HEIGHT 32

Adafruit_SSD1306 display(SCREEN_WIDTH, SCREEN_HEIGHT, &Wire, -1);
Adafruit_TMP117 tmp117;

void setup() {
  Serial.begin(115200);
  delay(1000);

  Wire.begin(SDA_PIN, SCL_PIN);

  if (!display.begin(SSD1306_SWITCHCAPVCC, 0x3C)) {
    Serial.println("OLED NOT FOUND");
    while (1);
  }

  if (!tmp117.begin()) {
    Serial.println("TMP117 NOT FOUND");

    display.clearDisplay();
    display.setTextColor(SSD1306_WHITE);
    display.setTextSize(1);
    display.setCursor(5, 12);
    display.print("TMP117 ERROR");
    display.display();

    while (1);
  }

  Serial.println("SYSTEM READY");
  startTelemetry();
}

void loop() {

  sensors_event_t temp;
  bool valid=tmp117.getEvent(&temp);

  float t = valid ? temp.temperature : NAN;
  publishTemperature(t,valid);

  Serial.print("Temperature: ");
  Serial.print(t, 1);
  Serial.println(" C");

  display.clearDisplay();
  display.setTextColor(SSD1306_WHITE);

  // Small thermometer icon
  display.drawCircle(8, 24, 5, SSD1306_WHITE);
  display.drawLine(8, 19, 8, 8, SSD1306_WHITE);
  display.drawLine(6, 8, 10, 8, SSD1306_WHITE);

  // Temperature value
  display.setTextSize(2);
  display.setCursor(22, 7);
  display.print(t, 1);

  // Degree symbol
  display.drawCircle(88, 9, 2, SSD1306_WHITE);

  // Celsius
  display.setCursor(94, 7);
  display.print("C");

  display.display();

  delay(1000);
}
