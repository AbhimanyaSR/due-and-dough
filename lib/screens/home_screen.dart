import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/screens/todo_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final TodoController todoController = Get.put(TodoController());

    return Scaffold(
      appBar: AppBar(title: Text("To do List")),

      floatingActionButton: FloatingActionButton(
        child: Icon(Icons.add),
        onPressed: () {
          
          Get.to(() => TodoScreen(index: null));
        },
      ),

      body: Obx(
        () => ListView.separated(
          itemCount: todoController.todos.length,
          separatorBuilder: (_, __) => Divider(),
          itemBuilder: (context, index) {
            final todo = todoController.todos[index];

            return Dismissible(
              key: UniqueKey(),

              onDismissed: (_) {
                final removed = todoController.todos[index];
                todoController.todos.removeAt(index);

                Get.snackbar(
                  'Task Removed',
                  'The task "${removed.text}" was removed.',
                  mainButton: TextButton(
                    onPressed: () {
                      // Insert back (undo)
                      todoController.todos.insert(index, removed);
                      if (Get.isSnackbarOpen) Get.back();
                    },
                    child: Text('Undo'),
                  ),
                );
              },

              child: ListTile(
                title: Text(
                  todo.text,
                  style: todo.done
                      ? TextStyle(
                          color: Colors.red,
                          decoration: TextDecoration.lineThrough,
                        )
                      : TextStyle(color: Colors.black),
                ),

                // Tap to edit
                onTap: () {
                  Get.to(() => TodoScreen(index: index));
                },

                leading: Checkbox(
                  value: todo.done,
                  onChanged: (value) {
                   var changed = todoController.todos[index];
                    changed.done = value!;
                    todoController.todos[index] = changed;
                  },
                ),

                trailing: Icon(Icons.chevron_right),
              ),
            );
          },
        ),
      ),
    );
  }
}
