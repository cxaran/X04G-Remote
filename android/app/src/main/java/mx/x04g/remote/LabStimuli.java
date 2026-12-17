package mx.x04g.remote;

import android.app.Activity;
import android.media.AudioAttributes;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.nfc.NfcAdapter;
import android.os.Handler;
import android.os.Looper;
import java.io.IOException;

/** Foreground-only controls for ordinary phone activity. Never accepts a remote code. */
final class LabStimuli {
    private static final int MAX_MS = 12000;
    private final Activity activity;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Runnable deadline = this::stop;
    private NfcAdapter reader;
    private AudioTrack tone;

    LabStimuli(Activity activity) {
        this.activity = activity;
    }

    String nfcStatus() {
        try {
            NfcAdapter adapter = NfcAdapter.getDefaultAdapter(activity);
            return adapter == null ? "missing" : adapter.isEnabled() ? "ready" : "off";
        } catch (RuntimeException unavailable) {
            return "missing";
        }
    }

    void start(boolean nfc, boolean audio, int limitMs) throws IOException {
        stop();
        if (limitMs < 1 || limitMs > MAX_MS) throw new IOException("Duración de prueba inválida.");
        if (activity.isFinishing() || activity.isDestroyed()) throw new IOException("Prueba interrumpida.");
        try {
            if (nfc) {
                NfcAdapter adapter = NfcAdapter.getDefaultAdapter(activity);
                if (adapter == null) throw new IOException("NFC no disponible en este teléfono.");
                if (!adapter.isEnabled()) throw new IOException("Activa NFC en Ajustes y vuelve a intentarlo.");
                reader = adapter;
                // Poll NFC-A without reading NDEF, storing tag data or sounding system feedback.
                adapter.enableReaderMode(activity, ignored -> {},
                    NfcAdapter.FLAG_READER_NFC_A | NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
                        | NfcAdapter.FLAG_READER_NO_PLATFORM_SOUNDS, null);
            }
            if (audio) playTone(limitMs);
            if (!ui.postDelayed(deadline, limitMs)) throw new IOException("Prueba interrumpida.");
        } catch (IOException e) {
            stop();
            throw e;
        } catch (RuntimeException e) {
            stop();
            throw new IOException("Android no pudo iniciar la prueba. Revisa NFC y la salida de audio.", e);
        }
    }

    private void playTone(int ms) throws IOException {
        AudioManager manager = activity.getSystemService(AudioManager.class);
        if (manager == null) throw new IOException("No se pudo acceder al audio.");
        if (manager.isStreamMute(AudioManager.STREAM_MUSIC)
                || manager.getStreamVolume(AudioManager.STREAM_MUSIC) == 0) {
            throw new IOException("El volumen multimedia está silenciado. Súbelo un poco y vuelve a probar.");
        }
        if (manager.getMode() != AudioManager.MODE_NORMAL) {
            throw new IOException("Termina la llamada antes de probar el audio.");
        }
        AudioDeviceInfo speaker = null;
        for (AudioDeviceInfo device : manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
            switch (device.getType()) {
                case AudioDeviceInfo.TYPE_BUILTIN_SPEAKER:
                    speaker = device;
                    break;
                case AudioDeviceInfo.TYPE_WIRED_HEADPHONES:
                case AudioDeviceInfo.TYPE_WIRED_HEADSET:
                case AudioDeviceInfo.TYPE_USB_HEADSET:
                case AudioDeviceInfo.TYPE_BLUETOOTH_A2DP:
                case AudioDeviceInfo.TYPE_BLE_HEADSET:
                case AudioDeviceInfo.TYPE_HEARING_AID:
                    throw new IOException("Desconecta los auriculares o el audio externo para usar el altavoz.");
            }
        }
        if (speaker == null) throw new IOException("Altavoz del teléfono no disponible.");

        // One quiet finite clip with 15 ms fades. Even if the UI stalls it cannot loop.
        final int rate = 16000, fade = 240;
        short[] samples = new short[rate * ms / 1000];
        for (int i = 0; i < samples.length; i++) {
            double envelope = Math.min(fade, Math.min(i, samples.length - 1 - i)) / (double) fade;
            samples[i] = (short) (2300 * envelope * Math.sin(2 * Math.PI * 440 * i / rate));
        }
        tone = new AudioTrack.Builder()
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(new AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setSampleRate(rate).build())
            .setBufferSizeInBytes(samples.length * 2).setTransferMode(AudioTrack.MODE_STATIC).build();
        if (tone.write(samples, 0, samples.length) != samples.length || !tone.setPreferredDevice(speaker)) {
            throw new IOException("No se pudo preparar el altavoz del teléfono.");
        }
        tone.play();
        AudioDeviceInfo output = tone.getRoutedDevice();
        if (tone.getPlayState() != AudioTrack.PLAYSTATE_PLAYING
                || (output != null && output.getType() != AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)) {
            throw new IOException("Selecciona el altavoz del teléfono como salida multimedia.");
        }
    }

    void stop() {
        ui.removeCallbacks(deadline);
        AudioTrack track = tone;
        tone = null;
        if (track != null) {
            try { track.pause(); } catch (RuntimeException ignored) {}
            try { track.release(); } catch (RuntimeException ignored) {}
        }
        NfcAdapter adapter = reader;
        reader = null;
        if (adapter != null) {
            try { adapter.disableReaderMode(activity); } catch (RuntimeException ignored) {}
        }
    }
}
