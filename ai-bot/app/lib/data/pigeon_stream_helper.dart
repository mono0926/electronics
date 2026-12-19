import 'dart:async';

/// Pigeon 31 の `Stream<T>`（単一購読 `StreamController`）を、
/// `EventChannel.receiveBroadcastStream()` と同様に再購読・複数購読可能な
/// broadcast stream へ変換するヘルパー。
///
/// - 最初のリスナー登録（0→1）で [createSource] を呼んでソースを購読する。
/// - 全リスナー解除（1→0）でソース購読を即キャンセルする。
/// - 次回の再購読（0→1）で改めて [createSource] を呼び直すため、
///   `Bad state: Stream has already been listened to.` を防止できる。
/// - 世代カウンタで旧購読の遅延イベント・エラー・完了を完全に無視する。
Stream<T> createReusablePigeonBroadcastStream<T>(
  Stream<T> Function() createSource, {
  void Function(Object error, StackTrace stackTrace)? onSourceError,
}) {
  var listenEpoch = 0;
  // Cancelled in controller's onCancel callback whenever listener count hits 0.
  // ignore: cancel_subscriptions
  StreamSubscription<T>? sourceSub;
  // Intentionally kept open so listeners can cancel and re-subscribe freely.
  // ignore: close_sinks
  late final StreamController<T> controller;

  controller = StreamController<T>.broadcast(
    onListen: () {
      if (sourceSub != null) {
        return;
      }
      final myEpoch = ++listenEpoch;
      sourceSub = createSource().listen(
        (event) {
          if (myEpoch == listenEpoch && !controller.isClosed) {
            controller.add(event);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (myEpoch != listenEpoch) {
            return;
          }
          if (onSourceError != null) {
            onSourceError(error, stackTrace);
          } else if (!controller.isClosed) {
            controller.addError(error, stackTrace);
          }
        },
        onDone: () {
          if (myEpoch == listenEpoch) {
            sourceSub = null;
          }
        },
      );
    },
    onCancel: () {
      listenEpoch++;
      final sub = sourceSub;
      sourceSub = null;
      if (sub != null) {
        unawaited(sub.cancel());
      }
    },
  );

  return controller.stream;
}
