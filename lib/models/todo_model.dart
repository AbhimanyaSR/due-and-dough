class Todo {
  String text;
  bool done;

  Todo({
    required this.text,
    this.done = false,
  });

  // Use this to create a modified copy (immutable-style updates)
  Todo copyWith({
    String? text,
    bool? done,
  }) {
    return Todo(
      text: text ?? this.text,
      done: done ?? this.done,
    );
  }

  // Convenience for toggling done state
  void toggleDone() {
    done = !done;
  }

  factory Todo.fromJson(Map<String, dynamic> json) {
    return Todo(
      text: json['text'] as String? ?? '',
      done: json['done'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'done': done,
      };
}
