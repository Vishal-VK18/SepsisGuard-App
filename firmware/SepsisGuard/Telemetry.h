#pragma once
#include <NimBLEDevice.h>
#include <esp_random.h>
#include "secrets.h"
// Define WATCH_PASSKEY in secrets.h, unique per provisioned device.
static_assert(WATCH_PASSKEY >= 100000 && WATCH_PASSKEY <= 999999);
static NimBLECharacteristic* telemetry;
static char bootId[17];
static uint32_t sequenceNumber;
static volatile uint16_t authorized = BLE_HS_CONN_HANDLE_NONE;
class GuardCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* server,NimBLEConnInfo& info) override {
    NimBLEDevice::startSecurity(info.getConnHandle());
  }
  void onAuthenticationComplete(NimBLEConnInfo& info) override {
    if (info.isEncrypted() && info.isAuthenticated()) authorized=info.getConnHandle();
    else NimBLEDevice::getServer()->disconnect(info.getConnHandle());
  }
  void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int) override {
    authorized=BLE_HS_CONN_HANDLE_NONE;
    NimBLEDevice::startAdvertising();
  }
};
static GuardCallbacks callbacks;
void startTelemetry(){
  snprintf(bootId,sizeof bootId,"%08lx%08lx",(unsigned long)esp_random(),(unsigned long)esp_random());
  NimBLEDevice::init("SepsisGuard");
  NimBLEDevice::setSecurityAuth(true,true,true);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_DISPLAY_ONLY);
  NimBLEDevice::setSecurityPasskey(WATCH_PASSKEY);
  auto server=NimBLEDevice::createServer();
  server->setCallbacks(&callbacks,false);
  auto service=server->createService("c3ea0100-57a4-4a81-8959-889ce360c001");
  auto identity=service->createCharacteristic("c3ea0101-57a4-4a81-8959-889ce360c001",NIMBLE_PROPERTY::READ|NIMBLE_PROPERTY::READ_ENC|NIMBLE_PROPERTY::READ_AUTHEN);
  char serial[16];
  snprintf(serial,sizeof serial,"SG-%012llX",ESP.getEfuseMac()&0xffffffffffffULL);
  identity->setValue(serial);
  telemetry=service->createCharacteristic("c3ea0102-57a4-4a81-8959-889ce360c001",NIMBLE_PROPERTY::NOTIFY|NIMBLE_PROPERTY::READ_ENC|NIMBLE_PROPERTY::READ_AUTHEN);
  service->start();
  auto adv=NimBLEDevice::getAdvertising();
  adv->addServiceUUID(service->getUUID());
  adv->enableScanResponse(true);
  adv->setName("SepsisGuard");
  adv->start();
}
void publishTemperature(float t,bool valid){
  const auto handle=authorized;
  if(handle==BLE_HS_CONN_HANDLE_NONE)return;
  char value[48],frame[220];
  if(valid&&isfinite(t))snprintf(value,sizeof value,"\"tmp\":\"OK\",\"temp\":%.1f",t);
  else strcpy(value,"\"tmp\":\"ERROR\"");
  int n=snprintf(frame,sizeof frame,"{\"v\":1,\"boot\":\"%s\",\"seq\":%lu,\"firmware\":\"tmp117-v1\",%s}\n",bootId,(unsigned long)sequenceNumber++,value);
  if(n<1||n>=sizeof frame)return;
  for(int i=0;i<n && handle==authorized;i+=20){
    if(!telemetry->notify((uint8_t*)frame+i,(n-i<20?n-i:20),handle))break;
  }
}
