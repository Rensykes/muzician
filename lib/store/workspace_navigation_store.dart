/// Lets any screen or sheet ask the app shell to show another workspace,
/// without a callback handed down to it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The shell's tabs, in navigation order: the index is the tab's.
enum AppWorkspace { fretboard, piano, roll, writer, settings }

/// One request to show [workspace], and its guided tour when [tour] is set.
/// Compared by identity, so asking twice for the same workspace is two requests.
@immutable
class WorkspaceRequest {
  // Not const: equal constants are one instance, and would be one request.
  // ignore: prefer_const_constructors_in_immutables
  WorkspaceRequest(this.workspace, {this.tour = false});
  final AppWorkspace workspace;

  /// Only the Writer has a tour, and starts it itself.
  final bool tour;
}

/// The latest request, null until the first one. It says what was asked for,
/// not which tab is showing: the user can have moved on since.
class WorkspaceNavigationNotifier extends Notifier<WorkspaceRequest?> {
  @override
  WorkspaceRequest? build() => null;

  /// Shows [workspace] exactly as tapping its tab does. Ignored while the app
  /// is still starting, when no workspace is on screen.
  void open(AppWorkspace workspace, {bool tour = false}) =>
      state = WorkspaceRequest(workspace, tour: tour);
}

final workspaceNavigationProvider =
    NotifierProvider<WorkspaceNavigationNotifier, WorkspaceRequest?>(
      WorkspaceNavigationNotifier.new,
    );
