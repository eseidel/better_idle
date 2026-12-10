import 'package:meta/meta.dart';

/// What is left of a character that died in a permadeath game mode.
///
/// A save with a gravestone is over: the engine stops advancing it and
/// refuses new actions. The save itself is kept until the player deletes it,
/// so dying never erases anything without the player saying so.
@immutable
class Gravestone {
  const Gravestone({required this.killedBy});

  factory Gravestone.fromJson(Map<String, dynamic> json) =>
      Gravestone(killedBy: json['killedBy'] as String);

  static Gravestone? maybeFromJson(Object? json) =>
      json == null ? null : Gravestone.fromJson(json as Map<String, dynamic>);

  /// What killed the character: a monster's name, or the skill (Thieving).
  final String killedBy;

  Map<String, dynamic> toJson() => {'killedBy': killedBy};

  @override
  bool operator ==(Object other) =>
      other is Gravestone && other.killedBy == killedBy;

  @override
  int get hashCode => killedBy.hashCode;
}
