package mx.x04g.remote;
import android.content.*;
import android.appwidget.AppWidgetManager;
import java.io.IOException;
import android.hardware.ConsumerIrManager;
import android.net.*;
import android.os.*;
import android.security.keystore.*;
import android.util.Base64;
import java.net.*;
import java.nio.ByteBuffer;
import java.security.*;
import java.util.*;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.*;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.*;
import static java.nio.charset.StandardCharsets.UTF_8;


import android.net.wifi.WifiManager;
import org.json.JSONObject;
import java.util.concurrent.locks.ReentrantLock;

/** Shared transport and credential store. No Flutter engine needed on a widget tap. */
final class WidgetBridge {
 final Context context;
 final SharedPreferences prefs;
 final ConsumerIrManager ir;
 private static final ReentrantLock radio=new ReentrantLock();
 private static volatile long lastRF=-10000;
 WidgetBridge(Context c){
  context=c.getApplicationContext();
  prefs=context.getSharedPreferences("remote",Context.MODE_PRIVATE);
  ir=(ConsumerIrManager)context.getSystemService(Context.CONSUMER_IR_SERVICE);
 }
 static boolean hasProfile(Context c){
  SharedPreferences p=c.getSharedPreferences("remote",Context.MODE_PRIVATE);
  return p.contains("id")&&p.contains("key");
 }
 static boolean hasIr(Context c){return new WidgetBridge(c).hasIr();}
 static String library(Context c)throws Exception{
  String s=new WidgetBridge(c).get("library");
  return s.isEmpty()?"[]":s;
 }
 String log(String action,String result){
  String ts=new java.text.SimpleDateFormat("dd/MM HH:mm:ss",Locale.ROOT).format(new java.util.Date());
  prefs.edit().putString("lastAction",ts+" · "+action+"\n"+result).apply();
  return result;
 }
 interface Transaction<T>{T perform()throws Exception;}
 static <T> T locked(Transaction<T> op)throws Exception{
  if(!radio.tryLock(450,TimeUnit.MILLISECONDS))throw new IOException("L20 ocupado. No se envió otra orden.");
  try{return op.perform();}finally{radio.unlock();}
 }
 InetAddress find(L20 dev,String last,boolean force,int budget)throws Exception{
  WifiManager.MulticastLock lock=null;
  try{
   try{
    WifiManager wm=(WifiManager)context.getSystemService(Context.WIFI_SERVICE);
    if(wm!=null){lock=wm.createMulticastLock("x04g:local");lock.acquire();}
   }catch(RuntimeException ignored){}
   InetAddress addr=dev.locate(last,force,budget);
   prefs.edit().putString("ip",addr.getHostAddress()).apply();
   return addr;
  }finally{if(lock!=null&&lock.isHeld())lock.release();}
 }
 static final String REMOTE="l20.alternate.enabled";
 String usedRoute="";
 static final String ENDPOINT="l20.alternate.origin", HOME_NETWORKS="phone.home.networks";
 boolean remoteEnabled(){return hasProfile(context)&&prefs.contains(ENDPOINT)&&prefs.getBoolean(REMOTE,false);}
 String endpoint()throws Exception{return get(ENDPOINT);}
 List<String> homeNetworks()throws Exception{return HomeNetworks.stored(get(HOME_NETWORKS));}
 boolean ssidAllowed(){
  return context.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION)==android.content.pm.PackageManager.PERMISSION_GRANTED;
 }
 @SuppressWarnings("deprecation")
 String wifiName(){
  if(!ssidAllowed())return "";
  try{
   WifiManager manager=(WifiManager)context.getSystemService(Context.WIFI_SERVICE);
   android.net.wifi.WifiInfo info=manager==null?null:manager.getConnectionInfo();
   return HomeNetworks.ssid(info==null?null:info.getSSID());
  }catch(RuntimeException denied){return "";}
 }
 String saveEndpoint(String value)throws Exception{
  RemoteEndpoint candidate=RemoteEndpoint.parse(value);
  new BridgeClient(get("id"),get("key"),candidate,false).probe();
  boolean keep=remoteEnabled();
  if(!prefs.edit().putString(ENDPOINT,transform(true,candidate.origin,localKey()))
     .putBoolean(REMOTE,keep).commit())throw new IOException("No se pudo guardar la dirección.");
  return candidate.origin;
 }
 L20Route preferred(boolean widget,boolean checking)throws Exception{
  // Fetch secrets before selecting a route. A storage failure is not a connectivity failure.
  String id=get("id"),key=get("key"),last=prefs.getString("ip","");
  boolean enabled=remoteEnabled();
  List<String> names=enabled?homeNetworks():Collections.emptyList();
  String current=names.isEmpty()?"":wifiName();
  boolean preferLocal=HomeNetworks.preferDirect(names,current,enabled);
  int budget=enabled?(widget?1600:2800):(widget?4100:checking?5200:10000);
  return L20Route.choose(()->{
   if(!preferLocal)return null;
   L20.Local network=lan();
   L20 dev=new L20(network,id,key);
   InetAddress a=find(dev,last,false,budget);
   return new L20Route(dev,a,false);
  },enabled?()->new BridgeClient(id,key,RemoteEndpoint.parse(endpoint()),widget).probe():null);
 }
 static String routeLabel(L20Route route){return route.remote?"remote":route.address.getHostAddress();}
 static String send(Context c,JSONObject b,boolean phone)throws Exception{
  return new WidgetBridge(c).dispatch(b,phone,true,0);
 }
 String dispatch(JSONObject b,boolean phone,boolean widget,int trialHz)throws Exception{
  boolean rf=b.getBoolean("rf");
  int times=rf?b.optInt("times",1):1;
  String action=(widget?"Widget":"App")+" · "+(rf?"RF ×"+times:phone?"IR móvil":"IR L20");
  try{
   String code=b.getString("code");
   if(phone){
    if(rf||L20.candidate(false,code)==null)throw new IOException("Señal incompatible con IR.");
    byte[] raw=Base64.decode(code,Base64.NO_WRAP);
    int[] pattern=new int[raw.length/2];
    for(int i=0;i<pattern.length;i++)pattern[i]=(raw[i*2]&255)|((raw[i*2+1]&255)<<8);
    int original=b.optInt("hz",38000);
    int used=emit(original,pattern,trialHz);
    String detail=original==used?used+" Hz":original+" → "+used+" Hz";
    return log(action+" · "+detail,"IR enviado desde el teléfono a "+used+" Hz.");
   }
   if(!hasProfile(context))throw new IOException("Vincula el perfil del L20 en Dispositivos.");
   return locked(()->{
    if(rf && SystemClock.elapsedRealtime()-lastRF<1500)throw new IOException("Pulsación repetida omitida.");
    L20Route route=preferred(widget,false);
    usedRoute=routeLabel(route);
    // Selection is over. Never fail over or retry after starting a control.
    try{
     String result=route.remote
       ?((BridgeClient)route.device.net).send(route,rf,code,times)
       :route.device.run(route.address,rf,"0",code,times,()->{});
     return log(action+" · "+(route.remote?"Ruta remota":usedRoute),result);
    }finally{if(rf)lastRF=SystemClock.elapsedRealtime();}
   });
  }catch(Exception e){
   String msg=e instanceof IOException&&e.getMessage()!=null?e.getMessage():"Verifica el perfil del L20 y la señal guardada.";
   log(action,msg);throw new IOException(msg,e);
  }
 }
 boolean hasIr(){
  try{return ir!=null&&ir.hasIrEmitter();}catch(RuntimeException ex){return false;}
 }
 ConsumerIrManager.CarrierFrequencyRange[] ranges(){
  try{return hasIr()?ir.getCarrierFrequencies():null;}catch(RuntimeException e){return null;}
 }
 static final String IR_WIDE="phone.ir.extended";
 IrCarrier irPolicy(){
  ConsumerIrManager.CarrierFrequencyRange[] rs=ranges();
  int[][] intervals=new int[rs==null?0:rs.length][];
  for(int i=0;i<intervals.length;i++){
   if(rs[i]!=null)intervals[i]=new int[]{rs[i].getMinFrequency(),rs[i].getMaxFrequency()};
  }
  return new IrCarrier(intervals,prefs.getBoolean(IR_WIDE,false));
 }
 String irInfo(){return irPolicy().description();}
 int emit(int hz,int[] pattern,int trialHz)throws IOException{
  if(!hasIr())throw new IOException("Android no ofrece acceso al emisor IR.");
  if(pattern.length<6||pattern.length>4096||hz<IrCarrier.MIN||hz>IrCarrier.MAX)throw new IOException("Parámetros IR no válidos.");
  long sum=0;
  for(int t:pattern){if(t<20||t>65535)throw new IOException("Pulso IR no válido.");sum+=t;}
  if(sum>=2000000)throw new IOException("La señal debe durar menos de dos segundos.");
  IrCarrier.Plan plan=irPolicy().plan(hz);
  int output=plan.output(trialHz);
  if(output==0)throw new IOException(plan.message());
  try{ir.transmit(output,pattern);}
  catch(RuntimeException e){throw new IOException("Android no pudo emitir a "+output+" Hz. Revisa el emisor en Dispositivos.");}
  return output;
 }
 static final String ALIAS="xremote.v1";
 static synchronized SecretKey localKey()throws Exception{
  KeyStore ks=KeyStore.getInstance("AndroidKeyStore");ks.load(null);
  if(ks.containsAlias(ALIAS))return (SecretKey)ks.getKey(ALIAS,null);
  KeyGenerator g=KeyGenerator.getInstance("AES","AndroidKeyStore");
  g.init(new KeyGenParameterSpec.Builder(ALIAS,3).setBlockModes("GCM").setEncryptionPaddings("NoPadding").build());
  return g.generateKey();
 }
 static String transform(boolean encrypt,String data,SecretKey k)throws Exception{
  Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
  if(encrypt){
   c.init(1,k);byte[] body=c.doFinal(data.getBytes(UTF_8));
   return Base64.encodeToString(ByteBuffer.allocate(12+body.length).put(c.getIV()).put(body).array(),2);
  }
  byte[] raw=Base64.decode(data,2);
  c.init(2,k,new GCMParameterSpec(128,raw,0,12));
  return new String(c.doFinal(raw,12,raw.length-12),UTF_8);
 }
 String get(String name)throws Exception{
  String data=prefs.getString(name,null);return data==null?"":transform(false,data,localKey());
 }
 void save(String name,String data)throws Exception{
  if(!prefs.edit().putString(name,transform(true,data,localKey())).commit())throw new java.io.IOException();
 }
 L20.Local lan()throws Exception{
  ConnectivityManager cm=(ConnectivityManager)context.getSystemService(Context.CONNECTIVITY_SERVICE);
  for(Network n:cm.getAllNetworks()){
   NetworkCapabilities c=cm.getNetworkCapabilities(n);LinkProperties p=cm.getLinkProperties(n);
   if(c==null||p==null||!c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)||!(c.hasTransport(1)||c.hasTransport(3)))continue;
   return new L20.Local(){
    public boolean accepts(InetAddress a){
     if(!(a instanceof Inet4Address)||!a.isSiteLocalAddress())return false;
     for(LinkAddress link:p.getLinkAddresses()){
      if(!(link.getAddress() instanceof Inet4Address)||link.getPrefixLength()<8)continue;
      int mask=-1<<(32-link.getPrefixLength());
      int x=ByteBuffer.wrap(a.getAddress()).getInt(),y=ByteBuffer.wrap(link.getAddress().getAddress()).getInt();
      if((x&mask)==(y&mask)&&(x&~mask)!=0&&(x&~mask)!=~mask&&x!=y)return true;
     }return false;
    }
    public Socket tcp()throws Exception{return n.getSocketFactory().createSocket();}
    public void bind(DatagramSocket s)throws Exception{n.bindSocket(s);}
   };
  }throw new java.io.IOException("Conéctate a la red WiFi del L20.");
 }
}
