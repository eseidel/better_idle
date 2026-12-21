import 'package:async_redux/async_redux.dart';
import 'package:flutter/widgets.dart';
import 'package:logic/logic.dart';

extension BuildContextExtension on BuildContext {
  /// The state; the widget rebuilds on every change, ticks included.
  GlobalState get state => getState<GlobalState>();

  /// The state, without rebuilding the widget when it changes.
  GlobalState read() => getRead<GlobalState>();

  /// The part of the state [selector] picks; the widget rebuilds only when
  /// that part changes.
  R select<R>(R Function(GlobalState state) selector) =>
      getSelect<GlobalState, R>(selector);
}
