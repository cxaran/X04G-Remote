package mx.x04g.remote;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.view.WindowManager;
import java.io.IOException;
import java.net.InetAddress;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.FutureTask;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.embedding.engine.FlutterEngine;

/** The experiment channel has no command, remote key or signal argument. */
final class LabBridge {
    private static final int DURATION_MS = 5000;
    private final MainActivity host;
    private final MethodChannel channel;
    private final LabStimuli stimuli;
    private final SharedPreferences records;
    private Trial current;
    private boolean paused, closed;

    LabBridge(MainActivity host, FlutterEngine engine) {
        this.host = host;
        stimuli = new LabStimuli(host);
        records = host.getSharedPreferences("lab433", Context.MODE_PRIVATE);
        channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "mx.x04g/lab");
        channel.setMethodCallHandler(this::call);
    }

    private void call(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "info": {
                Map<String, Object> info = new HashMap<>();
                info.put("nfc", stimuli.nfcStatus());
                info.put("linked", WidgetBridge.hasProfile(host));
                info.put("history", records.getString("history", "[]"));
                result.success(info);
                break;
            }
            case "record": {
                // Only locally generated, aggregate rows are sent by the page.
                String value = call.argument("history");
                if (value == null || value.length() > 16000) {
                    result.error("lab","Historial no válido.",null);
                } else {
                    records.edit().putString("history",value).apply();
                    result.success(null);
                }
                break;
            }
            case "start": {
                Integer mask = call.argument("mask");
                Boolean listen = call.argument("listen");
                if (mask == null || mask < 0 || mask > 7 || listen == null ||
                        !(call.arguments instanceof Map) || ((Map<?,?>)call.arguments).size() != 2) {
                    result.error("lab", "Perfil de prueba inválido.", null);
                    return;
                }
                if (closed || paused || current != null || host.isFinishing()) {
                    result.error("lab","Hay otra prueba en curso o la app está en pausa.",null);
                    return;
                }
                Trial next = new Trial(mask,listen,result);
                current = next;
                host.worker.execute(next);
                break;
            }
            case "stop":
                cancel();
                result.success(null);
                break;
            default: result.notImplemented();
        }
    }

    void pause() { paused = true; cancel(); }
    void resume() { paused = false; }
    void destroy() {
        closed = true;
        cancel();
        channel.setMethodCallHandler(null);
    }

    private void cancel() {
        if (current == null) return;
        current.cancelled = true;
        L20 device = current.receiver;
        if (device != null) device.cancel = true;
        release();
    }

    private void release() {
        stimuli.stop();
        host.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    }

    private final class Trial implements Runnable {
        final int mask;
        final boolean listen;
        final MethodChannel.Result result;
        volatile boolean cancelled;
        volatile L20 receiver;
        volatile long start;
        Trial(int mask,boolean listen,MethodChannel.Result result) {
            this.mask = mask; this.listen = listen; this.result = result;
        }

        void check() throws IOException {
            if (cancelled) throw new IOException("Prueba cancelada.");
        }

        void begin() {
            FutureTask<Void> ui = new FutureTask<>(() -> {
                check();
                if (current != this || paused || closed) throw new IOException("Prueba interrumpida.");
                stimuli.start((mask & 4) != 0, (mask & 2) != 0, DURATION_MS);
                host.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                start = SystemClock.elapsedRealtime();
                channel.invokeMethod("started",mask);
                return null;
            });
            host.runOnUiThread(ui);
            try {
                ui.get(3, TimeUnit.SECONDS);
            } catch (ExecutionException e) {
                throw new IllegalStateException(e.getCause());
            } catch (Exception e) {
                ui.cancel(false);
                throw new IllegalStateException(new IOException("La pantalla no respondió a tiempo."));
            }
        }

        String execute() throws Exception {
            check();
            if (!listen) {
                // No LAN, credentials or device discovery for the phone-only mode.
                begin();
                while (true) {
                    check();
                    long remaining = DURATION_MS - (SystemClock.elapsedRealtime() - start);
                    if (remaining <= 0) return "manual";
                    Thread.sleep(Math.min(remaining, 80));
                }
            }
            if (!WidgetBridge.hasProfile(host))
                throw new IOException("Vincula el L20 en Dispositivos para activar la escucha.");
            WidgetBridge local = host.local;
            receiver = new L20(local.lan(),local.get("id"),local.get("key"));
            check();
            InetAddress ip = local.find(receiver, local.prefs.getString("ip",""),false,10000);
            check();
            host.runOnUiThread(() -> {
                if (!closed && !cancelled) host.channel.invokeMethod("ip",ip.getHostAddress());
            });
            return receiver.observe433(ip,DURATION_MS,this::begin);
        }

        public void run() {
            try {
                String outcome = WidgetBridge.locked(this::execute);
                long elapsed = Math.max(0,SystemClock.elapsedRealtime() - start);
                host.runOnUiThread(() -> finish(outcome,(int)Math.min(DURATION_MS,elapsed),null));
            } catch (Exception error) {
                Throwable cause = error.getCause() instanceof IOException ? error.getCause() : error;
                String message = cause instanceof IOException && cause.getMessage() != null
                    ? cause.getMessage() : "No se pudo completar la prueba. Revisa el teléfono y la conexión.";
                host.runOnUiThread(() -> finish(null,0,message));
            }
        }

        void finish(String outcome, int elapsed, String error) {
            if (current != this) return;
            release();
            current = null;
            if (closed) return;
            if (cancelled) result.error("cancelled","Prueba cancelada.",null);
            else if (error != null) result.error("lab",error,null);
            else {
                Map<String,Object> row = new HashMap<>();
                row.put("status",outcome);
                row.put("ms",elapsed);
                result.success(row);
            }
        }
    }
}
