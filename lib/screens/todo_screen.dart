import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/todo_model.dart';

class TodoScreen extends StatelessWidget {
  final TodoController todoController = Get.find();
  final int? index;

  TodoScreen({this.index});

  @override
  Widget build(BuildContext context) {
    final bool isEditing =
        index != null && index! < todoController.todos.length;

    final TextEditingController textCtrl = TextEditingController(
      text: isEditing ? todoController.todos[index!].text : '',
    );

    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? "Edit Todo" : "Add Todo")),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            Expanded(
              child: TextField(
                controller: textCtrl,
                decoration:  InputDecoration(
                  hintText: "What do you want to do?",
                   border: InputBorder.none,
                ),
                keyboardType: TextInputType.multiline,
                style: const TextStyle(fontSize: 18),
                maxLines: null,
                expands: true,
              ),
            ),

             SizedBox(height: 20),

            SafeArea(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Cancel
                  ElevatedButton(
                    onPressed: () => Get.back(),
                    child: const Text("Cancel"),
                  ),
              
                  // Save / Add
                  ElevatedButton(
                    onPressed: () {
                      final text = textCtrl.text.trim();
              
                      // Validation
                      if (text.isEmpty) {
                        Get.snackbar("Error", "Todo cannot be empty");
                        return;
                      }
              
                      if (isEditing) {
                        // Update existing todo
                        todoController.todos[index!] =
                            todoController.todos[index!]
                        .copyWith(text: text);
                      } else {
                        // Add new todo
                        todoController.todos.add(Todo(text: text));
                      }
              
                      Get.back(); 
                    },
                    child: Text(isEditing ? "Save" : "Add"),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
