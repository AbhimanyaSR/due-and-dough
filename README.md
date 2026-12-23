# Due and Dough – Personal Productivity & Finance Manager

A Flutter-based personal productivity and finance management application designed to help users organize daily tasks, track income and expenses, manage borrowed money, and monitor their monthly financial balance.

## ✨ Overview

Due and Dough combines everyday task management with personal finance tracking in one simple application.

Whether you want to stay organized, understand your spending habits, or keep track of money borrowed from others, Due and Dough helps you manage everything in one place.

## 🚀 Features

### 1. Task Management
- Create and manage daily tasks.
- Edit and delete existing tasks.
- Mark tasks as completed or pending.
- Organize tasks and monitor completion progress.
- Maintain task data locally.

### 2. Personal Finance Management
- Add multiple income sources, including salary, freelance income, and other earnings.
- Record daily expenses.
- Categorize expenses such as Food, Travel, Shopping, Rent, Bills, and Others.
- Automatically calculate total income, expenses, and remaining balance.
- View monthly financial summaries.
- Navigate between previous and current months.
- Maintain monthly transaction history.

### 3. Borrowed Money Management
- Record money borrowed from friends, family, or other people.
- Maintain borrower/lender details.
- Track borrowed amounts and repayment dates.
- Record partial and full repayments.
- Calculate outstanding balances.
- Monitor pending repayments.

### 4. Financial Overview
- View monthly income.
- Monitor total expenses.
- Check available cash balance.
- Track outstanding borrowed amounts.
- Understand monthly spending and savings.

## 🛠️ Tech Stack

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform application development |
| Dart | Programming language |
| GetX | State management and navigation |
| GetStorage | Local data persistence |
| Material Design | User interface components |

## 📂 Project Structure

```text
lib/
├── controllers/
│   ├── todo_controller.dart
│   ├── finance_controller.dart
│   └── borrowed_controller.dart
│
├── models/
│   ├── todo_model.dart
│   ├── finance_model.dart
│   └── borrowed_model.dart
│
├── screens/
│   ├── home_screen.dart
│   ├── todo_screen.dart
│   ├── finance_screen.dart
│   ├── borrowed_screen.dart
│   └── splash_screen.dart
│
└── main.dart
```

*The structure above represents the intended feature organization; adjust filenames to match the final implementation.*

## ⚙️ Installation & Setup

### Prerequisites

- Flutter SDK
- Dart SDK
- Android Studio or Visual Studio Code
- Android Emulator or a physical Android device

### Clone the Repository

```bash
git clone https://github.com/AbhimanyaSR/todo_app.git
```

### Navigate to the Project

```bash
cd todo_app
```

### Install Dependencies

```bash
flutter pub get
```

### Run the Application

```bash
flutter run
```

## 💰 Financial Calculation

The application uses the following financial calculations:

**Remaining Cash Balance**

```text
Total Income + Borrowed Money Received
- Total Expenses - Repayments
```

**Outstanding Borrowed Amount**

```text
Total Borrowed Amount - Total Repayments
```

Borrowed money is tracked separately from earned income to provide a clearer picture of personal finances.

## 🎯 Project Goals

- Simplify daily task management.
- Encourage better financial awareness.
- Help users monitor monthly spending.
- Maintain organized income and expense records.
- Make borrowed money and repayment tracking easier.

## 🔮 Future Improvements

- Expense analytics and interactive charts.
- Monthly budget planning.
- Spending limit notifications.
- Data export to PDF and Excel.
- Cloud backup and synchronization.
- Dark mode.
- Recurring income and expense management.

## 👨‍💻 Developer

**Abhimanya S Ramesh**

Flutter Developer

- GitHub: [AbhimanyaSR](https://github.com/AbhimanyaSR)
- Repository: [Due and Dough](https://github.com/AbhimanyaSR/todo_app)

---

*Built with Flutter and Dart.*
