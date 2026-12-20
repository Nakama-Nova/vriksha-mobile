import 'package:flutter/material.dart';

import 'kit.dart';
import 'screens/accounts_screen.dart';
import 'screens/activity_screen.dart';
import 'screens/budgets_screen.dart';
import 'screens/buyers_screen.dart';
import 'screens/demolition_screen.dart';
import 'screens/designs_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/journal_screen.dart';
import 'screens/labour_screen.dart';
import 'screens/leave_screen.dart';
import 'screens/letters_screen.dart';
import 'screens/loans_screen.dart';
import 'screens/machines_screen.dart';
import 'screens/materials_screen.dart';
import 'screens/new_bill_screen.dart';
import 'screens/estimates_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/places_screen.dart';
import 'screens/profit_screen.dart';
import 'screens/purchases_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/restoration_screen.dart';
import 'screens/roles_screen.dart';
import 'screens/scans_screen.dart';
import 'screens/staff_screen.dart';
import 'screens/statutory_screen.dart';
import 'screens/shop_settings_screen.dart';
import 'screens/stock_screen.dart';
import 'screens/tasks_screen.dart';
import 'screens/till_screen.dart';
import 'screens/timber_screen.dart';
import 'screens/wages_screen.dart';
import 'screens/website_screen.dart';
import 'screens/workforce_screen.dart';
import 'screens/workshop_screens.dart';
import 'lang.dart';

/// One screen of the desktop's sidebar. [section] is the heading it sits under (Home has none).
class Module {
  const Module(this.id, this.label, this.emoji, this.build, {this.section});
  final String id;
  final String label;
  final String emoji;
  final String? section;
  final Widget Function(BuildContext) build;
}

/// Same order, headings and names as the desktop's side panel (NAV_ITEMS and NAV_SECTIONS in
/// its main_window.py).
List<Module> get modules => <Module>[
  Module('home', 'Home'.tr, '🏠', (_) => const HomeScreen()),
  // The staff task board: my cards, and my team's when people report to me.
  Module('tasks', 'My tasks'.tr, '✅', (c) {
    final s = AppScope.of(c);
    return TasksScreen(session: s.session, onSignOut: s.onSignOut);
  }),
  Module('bill', 'New Bill'.tr, '🧾', (_) => const NewBillScreen(), section: 'Selling'.tr),
  Module('till', 'Till'.tr, '🧮', (_) => const TillScreen(), section: 'Selling'.tr),
  Module('history', 'Bill History'.tr, '📜',(_) => const HistoryScreen(), section: 'Selling'.tr),
  Module('orders', 'Orders'.tr, '📋', (_) => const OrdersScreen(), section: 'Selling'.tr),
  Module('estimates', 'Estimates'.tr, '📐', (_) => const EstimatesScreen(), section: 'Selling'.tr),
  Module('buyers', 'Buyers'.tr, '👤', (_) => const BuyersScreen(), section: 'Selling'.tr),
  Module('letters', 'Letters'.tr, '✉️', (_) => const LettersScreen(), section: 'Selling'.tr),
  Module('stock', 'Stock'.tr, '📦', (_) => const StockScreen(), section: 'Stock and buying'.tr),
  Module('materials', 'Materials'.tr, '🌳', (_) => const MaterialsScreen(), section: 'Stock and buying'.tr),
  Module('timber', 'Timber'.tr, '🪵', (_) => const TimberScreen(), section: 'Stock and buying'.tr),
  Module('demolition', 'Demolition'.tr, '🏚️', (_) => const DemolitionScreen(), section: 'Stock and buying'.tr),
  Module('purchases', 'Purchases'.tr, '🛒', (_) => const PurchasesScreen(), section: 'Stock and buying'.tr),
  Module('places', 'Places'.tr, '📍', (_) => const PlacesScreen(), section: 'Stock and buying'.tr),
  Module('production', 'Production'.tr, '🔨', (_) => const ProductionScreen(), section: 'Workshop'.tr),
  // The desktop's 3D Lab opens a web viewer; the phone's part of it is capturing scans.
  Module('lab', '3D Lab'.tr, '🧊', (c) {
    final s = AppScope.of(c);
    return ScansScreen(session: s.session, onSignOut: s.onSignOut);
  }, section: 'Workshop'.tr),
  Module('restoration', 'Restoration'.tr, '🏛️', (_) => const RestorationScreen(), section: 'Workshop'.tr),
  Module('designs', 'Designs'.tr, '🎨', (_) => const DesignsScreen(), section: 'Workshop'.tr),
  Module('machines', 'Machines and tools'.tr, '🛠️', (_) => const MachinesScreen(), section: 'Workshop'.tr),
  Module('workforce', 'Attendance'.tr, '👷', (_) => const WorkforceScreen(), section: 'People and pay'.tr),
  Module('leave', 'Leave'.tr, '📅', (_) => const LeaveScreen(), section: 'People and pay'.tr),
  Module('wages', 'Wages'.tr, '💰', (_) => const WagesScreen(), section: 'People and pay'.tr),
  Module('labour', 'Daily labour'.tr, '🧺', (_) => const LabourScreen(), section: 'People and pay'.tr),
  Module('statutory', 'Statutory pay'.tr, '🧾', (_) => const StatutoryScreen(), section: 'People and pay'.tr),
  Module('staff', 'Staff'.tr, '👥', (_) => const StaffScreen(), section: 'People and pay'.tr),
  Module('expenses', 'Expenses'.tr, '💸', (_) => const ExpensesScreen(), section: 'Money'.tr),
  Module('profit', 'Profit'.tr, '💹', (_) => const ProfitScreen(), section: 'Money'.tr),
  Module('budgets', 'Budgets'.tr, '🎯', (_) => const BudgetsScreen(), section: 'Money'.tr),
  Module('accounts', 'Accounts'.tr, '📒', (_) => const AccountsScreen(), section: 'Money'.tr),
  Module('loans', 'Loans'.tr, '🤝', (_) => const LoansScreen(), section: 'Money'.tr),
  Module('reports', 'Reports'.tr, '📊', (_) => const ReportsScreen(), section: 'Money'.tr),
  Module('website', 'Website editor'.tr, '🌐', (_) => const WebsiteEditorScreen(), section: 'Website'.tr),
  Module('journal', 'Journal'.tr, '📰', (_) => const JournalScreen(), section: 'Website'.tr),
  Module('shop', 'Shop settings'.tr, '⚙️', (_) => const ShopSettingsScreen(), section: 'Access'.tr),
  Module('roles', 'Roles'.tr, '🔑', (_) => const RolesScreen(), section: 'Access'.tr),
  Module('activity', 'Activity'.tr, '🕘', (_) => const ActivityScreen(), section: 'Access'.tr),
  Module('backup', 'Backup'.tr, '☁', (_) => const BackupScreen(), section: 'Access'.tr),
];
