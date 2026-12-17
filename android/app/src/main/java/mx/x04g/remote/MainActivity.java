package mx.x04g.remote;
import android.content.*;
import org.json.JSONObject;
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

public class MainActivity extends FlutterActivity {
 final ExecutorService worker=Executors.newSingleThreadExecutor();
 volatile L20 active;
 volatile boolean stopping;
 MethodChannel channel;
 LocalFiles files;
 CatalogStore catalog;
 LabBridge lab;
 ConnectivityManager manager;
 ConnectivityManager.NetworkCallback observer;
 final Handler ui=new Handler(Looper.getMainLooper());
 final Runnable changed=()->{
  if(channel!=null && !isDestroyed() && hasWindowFocus())channel.invokeMethod("network",true);
 };
 void watchLan(){
  manager=(ConnectivityManager)getSystemService(CONNECTIVITY_SERVICE);
  observer=new ConnectivityManager.NetworkCallback(){
   private void refresh(){ui.removeCallbacks(changed);ui.postDelayed(changed,900);}
   @Override public void onAvailable(Network n){refresh();}
   @Override public void onLost(Network n){refresh();}
   @Override public void onLinkPropertiesChanged(Network n, LinkProperties p){refresh();}
  };
  try{manager.registerNetworkCallback(new NetworkRequest.Builder()
     .addTransportType(NetworkCapabilities.TRANSPORT_CELLULAR)
     .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
     .addTransportType(NetworkCapabilities.TRANSPORT_ETHERNET).build(),observer);}
  catch(RuntimeException ex){observer=null;}
 }
 @Override protected void onActivityResult(int request,int result,Intent data){
  if(files!=null&&files.handle(request,result,data))return;
  super.onActivityResult(request,result,data);
 }

 static final int SSID_ACCESS=7909;
 MethodChannel.Result wifiResult;
 boolean readAfterGrant;
 void resolveWifi(){
  MethodChannel.Result result=wifiResult;
  wifiResult=null;
  if(result==null)return;
  if(!readAfterGrant){result.success(local.ssidAllowed());return;}
  if(!local.ssidAllowed()){
   result.error("permission","Para leer el WiFi permite la ubicación precisa en los ajustes de X04G.",null);return;
  }
  String ssid=local.wifiName();
  if(ssid.isEmpty())result.error("wifi","Comprueba que el WiFi y la ubicación estén activos.",null);
  else result.success(ssid);
 }
 void requestWifi(MethodChannel.Result result,boolean read){
  if(wifiResult!=null){result.error("busy","Hay una solicitud de WiFi en curso.",null);return;}
  wifiResult=result;readAfterGrant=read;
  if(local.ssidAllowed()){resolveWifi();return;}
  try{
   requestPermissions(new String[]{android.Manifest.permission.ACCESS_COARSE_LOCATION,
        android.Manifest.permission.ACCESS_FINE_LOCATION},SSID_ACCESS);
  }catch(RuntimeException ignored){resolveWifi();}
 }
 @Override public void onRequestPermissionsResult(int request,String[] permissions,int[] grants){
  if(request==SSID_ACCESS){resolveWifi();return;}
  super.onRequestPermissionsResult(request,permissions,grants);
 }

 SharedPreferences prefs;
 WidgetBridge local;
 Object perform(MethodCall m)throws Exception{
  String text=m.argument("text");
  switch(m.method){
   case "listWidgets":{
    List<Map<String,Object>> widgets=new ArrayList<>();
    for(int id:RemoteWidget.ids(this)){
     JSONObject cfg=RemoteWidget.style(this,id);
     Map<String,Object> item=new HashMap<>();
     item.put("id",id);
     item.put("description",cfg.optString("description","Configurar botón"));
     item.put("label",cfg.optString("label"));
     item.put("target",cfg.optString("id"));
     item.put("phone",cfg.optBoolean("phone"));
     java.io.ByteArrayOutputStream out=new java.io.ByteArrayOutputStream();
     android.graphics.Bitmap preview=WidgetArt.image(cfg,false);
     preview.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out);
     preview.recycle();
     item.put("image",out.toByteArray());
     widgets.add(item);
    }
    return widgets;
   }
   case "load":return Arrays.asList(local.get("library"),local.get("id"),prefs.getString("ip",""),String.valueOf(local.hasIr()),Build.MANUFACTURER+" "+Build.MODEL+" · Android "+Build.VERSION.RELEASE,local.irInfo(),String.valueOf(prefs.getBoolean(WidgetBridge.IR_WIDE,false)),String.valueOf(local.remoteEnabled()),local.endpoint());
   case "homeNetworks":return local.homeNetworks();
   case "saveHomeNetworks":return WidgetBridge.<List<String>>locked(()->{
    if(!WidgetBridge.hasProfile(this))throw new IOException("Primero vincula el L20.");
    List<String> names=HomeNetworks.validate(m.argument("names"));
    local.save(WidgetBridge.HOME_NETWORKS,new org.json.JSONArray(names).toString());
    return names;
   });
   case "saveEndpoint":return WidgetBridge.<String>locked(()->{
    if(!WidgetBridge.hasProfile(this))throw new IOException("Primero vincula el L20.");
    return local.saveEndpoint(m.argument("text"));
   });
   case "clearEndpoint":return WidgetBridge.<Boolean>locked(()->{
    if(!prefs.edit().remove(WidgetBridge.ENDPOINT).remove(WidgetBridge.REMOTE).commit())
     throw new IOException("No se pudo quitar la dirección.");
    return true;
   });
   case "setRemote":return WidgetBridge.<Boolean>locked(()->{
    if(!WidgetBridge.hasProfile(this))throw new IOException("Primero vincula el L20.");
    boolean enabled=Boolean.TRUE.equals(m.argument("enabled"));
    if(enabled&&local.endpoint().isEmpty())throw new IOException("Configura primero la dirección remota.");
    if(!prefs.edit().putBoolean(WidgetBridge.REMOTE,enabled).commit())
     throw new IOException("No se pudo guardar la preferencia de conexión.");
    return enabled;
   });
   case "testRemote":return WidgetBridge.<Boolean>locked(()->{
    if(!WidgetBridge.hasProfile(this))throw new IOException("Primero vincula el L20.");
    new BridgeClient(local.get("id"),local.get("key"),RemoteEndpoint.parse(local.endpoint()),false).probe();
    return true;
   });
   case "check":return WidgetBridge.<String>locked(()->{
    if(!WidgetBridge.hasProfile(this))throw new IOException("Primero vincula el L20.");
    return WidgetBridge.routeLabel(local.preferred(false,true));
   });
   case "irPlan":{
    List<Integer> values=m.argument("hz");
    if(values==null||values.size()>128)throw new IOException("Revisa las frecuencias del perfil.");
    IrCarrier policy=local.irPolicy();
    Map<Integer,Object> result=new HashMap<>();
    for(int requested:values)result.put(requested,policy.plan(requested).asMap());
    return result;
   }
   case "irExtended":{
    boolean enabled=Boolean.TRUE.equals(m.argument("enabled"));
    if(!prefs.edit().putBoolean(WidgetBridge.IR_WIDE,enabled).commit())
     throw new IOException("No se pudo guardar la preferencia IR.");
    return enabled;
   }
   case "save":local.save("library",text);return true;
   case "profile":return WidgetBridge.<Boolean>locked(()->{
    String id=m.argument("id"),secret=m.argument("text");
    if(!id.matches("[a-zA-Z0-9_-]{1,128}")||secret.getBytes(UTF_8).length!=16)throw new Exception();
    SecretKey k=WidgetBridge.localKey();
    if(!prefs.edit().putString("id",WidgetBridge.transform(true,id,k)).putString("key",WidgetBridge.transform(true,secret,k)).remove("ip").remove(WidgetBridge.REMOTE).remove(WidgetBridge.ENDPOINT).commit())throw new Exception();
    return true;
   });
   case "seal":case "unseal":{
    boolean enc=m.method.equals("seal");byte[] salt=new byte[16];
    if(enc)new SecureRandom().nextBytes(salt);
    else{String[] items=text.split("\\.");if(items.length!=3||!items[0].equals("XREMOTE1"))throw new Exception();salt=Base64.decode(items[1],2);if(salt.length!=16)throw new IOException("Archivo inválido.");text=items[2];}
    String pass=m.argument("password");
    byte[] k=SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(new PBEKeySpec(pass.toCharArray(),salt,310000,256)).getEncoded();
    return (enc?"XREMOTE1."+Base64.encodeToString(salt,2)+".":"")+WidgetBridge.transform(enc,text,new SecretKeySpec(k,"AES"));
   }
   case "lastAction":return prefs.getString("lastAction","");
   case "send":case "phone":{
    JSONObject button=new JSONObject((Map<?,?>)m.arguments);
    boolean byPhone="phone".equals(m.method);
    int trial=byPhone?button.optInt("trialHz",0):0;
    String result=local.dispatch(button,byPhone,false,trial);
    if(m.method.equals("send")){
     String ip=local.usedRoute;
     runOnUiThread(()->channel.invokeMethod("ip",ip));
    }
    return result;
   }
  }
  return WidgetBridge.<Object>locked(()->{
  if(!WidgetBridge.hasProfile(this))throw new IOException("Primero importa el perfil privado del L20.");
  L20 dev=new L20(local.lan(),local.get("id"),local.get("key"));active=dev;
  if(stopping)throw new IOException("Cancelado");
  String last=m.method.equals("ipHint")?m.<String>argument("text"):prefs.getString("ip","");
  InetAddress a=local.find(dev,last,m.method.equals("find"),17000);
  String ip=a.getHostAddress();
  runOnUiThread(()->channel.invokeMethod("ip",ip));
  if(m.method.equals("find")||m.method.equals("ipHint"))return ip;
  if(m.method.equals("optical")){
   int[] challenge=OpticalTest.challenge();
   String received=dev.run(a,false,"0",null,1,()->{
    try{
     Thread.sleep(650);
     if(dev.cancel)throw new IOException("Prueba cancelada.");
     local.emit(38000,challenge,0);
    }catch(Exception e){throw new IllegalStateException(e);}
   });
   return OpticalTest.matches(challenge,received);
  }
  if(!m.method.equals("learn"))throw new IOException("Acción desconocida.");
  return dev.run(a,Boolean.TRUE.equals(m.argument("rf")),m.argument("freq"),null,1,()->runOnUiThread(()->channel.invokeMethod("ready",true)));
  });
 }
 boolean takeWidget(){
  if(!"mx.x04g.FAVORITE".equals(getIntent().getAction()))return false;
  getIntent().setAction(null);return true;
 }
 @Override protected void onNewIntent(Intent intent){super.onNewIntent(intent);setIntent(intent);if(channel!=null)channel.invokeMethod("wake",true);}
 @Override public void configureFlutterEngine(FlutterEngine engine){
  super.configureFlutterEngine(engine);
  catalog=new CatalogStore(this,engine);
  files=new LocalFiles(this,worker);
  prefs=getSharedPreferences("remote",MODE_PRIVATE);
  local=new WidgetBridge(this);
  channel=new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"mx.x04g/local");
  lab=new LabBridge(this,engine);
  watchLan();
  channel.setMethodCallHandler((m,r)->{
   if(m.method.equals("currentWifi")||m.method.equals("allowWifi")){
    requestWifi(r,m.method.equals("currentWifi"));return;
   }
   if(m.method.equals("wifiPermission")){r.success(local.ssidAllowed());return;}
   if(m.method.equals("openFile")){files.request(r,null,false);return;}
   if(m.method.equals("writeFile")){files.request(r,m.argument("text"),Boolean.TRUE.equals(m.argument("backup")));return;}
   if(m.method.equals("editWidget")){
    Integer id=m.argument("id");
    if(id==null||!RemoteWidget.owns(this,id)){r.success(false);return;}
    try{
     startActivity(new Intent(this,WidgetEditor.class)
       .setAction(android.appwidget.AppWidgetManager.ACTION_APPWIDGET_CONFIGURE)
       .putExtra(android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_ID,id));
     r.success(true);
    }catch(RuntimeException ex){r.success(false);}
    return;
   }
   if(m.method.equals("pin")){
    try{
     RemoteWidget.configure(this,m.argument("id"));r.success(true);
    }catch(RuntimeException ex){r.success(false);}
    return;
   }
   if(m.method.equals("widget")){prefs.edit().putString("widget",m.argument("text")).apply();RemoteWidget.refresh(this);r.success(true);return;}
   if(m.method.equals("take")){r.success(takeWidget());return;}
   if(m.method.equals("cancel")){L20 d=active;if(d!=null){stopping=true;d.cancel=true;}r.success(null);return;}
   if(m.method.equals("share")){
    startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,(String)m.argument("text")),"Compartir control cifrado"));r.success(true);return;
   }
   worker.execute(()->{
    try{Object value=perform(m);runOnUiThread(()->r.success(value));}
    catch(Exception e){Throwable cause=e.getCause() instanceof IOException?e.getCause():e;String msg=cause instanceof IOException&&cause.getMessage()!=null?cause.getMessage():"Revisa los datos, la contraseña o el dispositivo.";
     runOnUiThread(()->r.error("local",msg,null));}
    finally{active=null;stopping=false;}
   });
  });
 }
 @Override protected void onPause(){if(lab!=null)lab.pause();super.onPause();}
 @Override protected void onResume(){super.onResume();if(lab!=null)lab.resume();}
 @Override protected void onDestroy(){if(lab!=null)lab.destroy();if(catalog!=null)catalog.close();if(observer!=null)manager.unregisterNetworkCallback(observer);ui.removeCallbacks(changed);L20 d=active;if(d!=null)d.cancel=true;worker.shutdown();super.onDestroy();}
}




