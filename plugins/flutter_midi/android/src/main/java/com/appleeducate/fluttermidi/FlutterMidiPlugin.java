package com.appleeducate.fluttermidi;

import androidx.annotation.NonNull;
import android.os.Handler;
import android.os.Looper;
import cn.sherlock.com.sun.media.sound.SF2Soundbank;
import cn.sherlock.com.sun.media.sound.SoftSynthesizer;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;
import java.io.File;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import jp.kshoji.javax.sound.midi.InvalidMidiDataException;
import jp.kshoji.javax.sound.midi.MidiUnavailableException;
import jp.kshoji.javax.sound.midi.Receiver;
import jp.kshoji.javax.sound.midi.ShortMessage;

/** FlutterMidiPlugin */
public class FlutterMidiPlugin implements FlutterPlugin, MethodCallHandler {
  private MethodChannel channel;
  private SoftSynthesizer synth;
  private Receiver recv;
  private final ExecutorService synthExecutor = Executors.newSingleThreadExecutor();
  private final Handler mainHandler = new Handler(Looper.getMainLooper());

  @Override
  public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    onAttachedToEngine(binding.getBinaryMessenger());
  }

  private void onAttachedToEngine(BinaryMessenger messenger) {
    channel = new MethodChannel(messenger, "flutter_midi");
    channel.setMethodCallHandler(this);
  }

  @Override
  public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    if (channel != null) {
      channel.setMethodCallHandler(null);
      channel = null;
    }
    synthExecutor.shutdownNow();
    synchronized (this) {
      closeSynthLocked();
    }
  }

  /** Zavře předchozí synth. Volat synchronizovaně / z background threadu. */
  private void closeSynthLocked() {
    recv = null;
    if (synth != null) {
      try {
        synth.close();
      } catch (Exception ignored) {
      }
      synth = null;
    }
  }

  /**
   * Těžké načtení 92MB sf2 mimo main thread, jinak novější Android
   * padá do ANR. Výsledek se vrací na main threadu.
   */
  private void prepareInBackground(final String path, final Result result, final String errorCode) {
    synthExecutor.execute(() -> {
      final SoftSynthesizer next;
      try {
        File file = new File(path);
        SF2Soundbank sf = new SF2Soundbank(file);
        next = new SoftSynthesizer();
        next.open();
        next.loadAllInstruments(sf);
        next.getChannels()[0].programChange(0);
        next.getChannels()[1].programChange(1);
      } catch (IOException | MidiUnavailableException e) {
        e.printStackTrace();
        final String msg = e.getMessage();
        mainHandler.post(() -> result.error(errorCode, msg, null));
        return;
      } catch (Exception e) {
        e.printStackTrace();
        mainHandler.post(() -> result.error(errorCode, e.toString(), null));
        return;
      }
      synchronized (FlutterMidiPlugin.this) {
        closeSynthLocked();
        synth = next;
        try {
          recv = synth.getReceiver();
        } catch (Exception e) {
          e.printStackTrace();
          closeSynthLocked();
          mainHandler.post(() -> result.error(errorCode, e.toString(), null));
          return;
        }
      }
      mainHandler.post(() -> result.success(null));
    });
  }

  /** Plugin registration for v1 embedding was removed - v1 embedding is no longer supported. */

  @Override
  public void onMethodCall(MethodCall call, @NonNull Result result) {
    if (call.method.equals("prepare_midi")) {
      String path = call.argument("path");
      if (path == null) {
        result.error("PREPARE_FAILED", "Missing path", null);
        return;
      }
      prepareInBackground(path, result, "PREPARE_FAILED");
    } else if (call.method.equals("change_sound")) {
      String path = call.argument("path");
      if (path == null) {
        result.error("CHANGE_SOUND_FAILED", "Missing path", null);
        return;
      }
      prepareInBackground(path, result, "CHANGE_SOUND_FAILED");
    } else if (call.method.equals("play_midi_note")) {
      Integer _note = call.argument("note");
      if (recv == null || _note == null) {
        result.error("NOT_READY", "Synthesizer not prepared", null);
        return;
      }
      try {
        ShortMessage msg = new ShortMessage();
        msg.setMessage(ShortMessage.NOTE_ON, 0, _note, 127);
        recv.send(msg, -1);
        result.success(null);
      } catch (InvalidMidiDataException e) {
        e.printStackTrace();
        result.error("PLAY_FAILED", e.getMessage(), null);
      }
    } else if (call.method.equals("stop_midi_note")) {
      Integer _note = call.argument("note");
      if (recv == null || _note == null) {
        result.error("NOT_READY", "Synthesizer not prepared", null);
        return;
      }
      try {
        ShortMessage msg = new ShortMessage();
        msg.setMessage(ShortMessage.NOTE_OFF, 0, _note, 127);
        recv.send(msg, -1);
        result.success(null);
      } catch (InvalidMidiDataException e) {
        e.printStackTrace();
        result.error("STOP_FAILED", e.getMessage(), null);
      }
    } else {
      result.notImplemented();
    }
  }
}
