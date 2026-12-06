import 'package:flutter/services.dart';

/// Accumulates logical volume changes in whole percent steps.
///
/// Android's `STREAM_MUSIC` has a small number of discrete steps (often ~15),
/// so a single 2% logical change may not move the hardware level. By keeping a
/// running logical percent and applying its rounded value on every press,
/// repeated presses accumulate until they cross a real step — giving the feel
/// of a smooth 2% adjustment.
class VolumeAccumulator {
  /// Logical step per press, in percent.
  final int step;

  int _percent;

  VolumeAccumulator({this.step = 2, int initialPercent = 100})
      : _percent = initialPercent.clamp(0, 100).toInt();

  /// The current logical volume percent (0…100).
  int get percent => _percent;

  /// Raises the volume by [step], clamped to 100, and returns the new percent.
  int increase() {
    _percent = (_percent + step).clamp(0, 100).toInt();
    return _percent;
  }

  /// Lowers the volume by [step], clamped to 0, and returns the new percent.
  int decrease() {
    _percent = (_percent - step).clamp(0, 100).toInt();
    return _percent;
  }

  /// Resets the logical percent to [percent] (clamped to 0…100).
  void reset(int percent) {
    _percent = percent.clamp(0, 100).toInt();
  }
}

/// Controls the device's media volume (`STREAM_MUSIC`) through a native
/// channel backed by Android's [AudioManager].
///
/// Only the media stream is touched here. The ring/notification/alarm streams
/// belong to the app's native quiet mode and are deliberately left alone.
class MusicVolumeService {
  static const MethodChannel _channel = MethodChannel('datapocket/volume');

  /// Step applied per button press, in percent.
  static const int stepPercent = 2;

  final VolumeAccumulator _accumulator =
      VolumeAccumulator(step: stepPercent);

  /// The last known logical media volume, in percent.
  int get percent => _accumulator.percent;

  Future<int> _readDevicePercent() async {
    final result = await _channel.invokeMethod<int>('getMusicVolume');
    return result ?? _accumulator.percent;
  }

  Future<void> _apply(int percent) async {
    await _channel.invokeMethod<void>(
      'setMusicVolumePercent',
      <String, dynamic>{'percent': percent},
    );
  }

  /// Syncs the logical accumulator with the current device media volume and
  /// returns that value.
  Future<int> syncFromDevice() async {
    final current = await _readDevicePercent();
    _accumulator.reset(current);
    return _accumulator.percent;
  }

  /// Raises the media volume by one logical step and returns the new percent.
  Future<int> increase() async {
    final value = _accumulator.increase();
    await _apply(value);
    return value;
  }

  /// Lowers the media volume by one logical step and returns the new percent.
  Future<int> decrease() async {
    final value = _accumulator.decrease();
    await _apply(value);
    return value;
  }
}
