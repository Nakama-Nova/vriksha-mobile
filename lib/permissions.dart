/// What the built-in roles may do, as the backend's actions. Used only while the server has
/// not said (an old server with no GET /iam/me, or no answer yet on a first offline start),
/// so the app behaves as it did when roles were a fixed list. A copy of the desktop's
/// services/builtin_roles.py, which copies the backend's app/iam/defaults.py.
const _paymaster = [
  'payroll:summary:read', 'payroll:entry:write', 'payroll:advance:write',
  'payroll:payment:create', 'payroll:records:read_all',
];
const _attendanceDesk = ['attendance:record:write', 'attendance:record:read_all'];
const _attendanceBoss = [..._attendanceDesk, 'attendance:record:edit', 'attendance:presence:mark'];
const _salesDesk = [
  'pos:till:open', 'sales:sale:create', 'sales:sale:read', 'sales:order:create', 'sales:order:read',
  'sales:order:payment_add', 'sales:order:invoice', 'sales:invoice:read',
  'sales:customer:read', 'sales:customer:write', 'purchases:purchase:read',
  'sales:payment:add', 'sales:credit_note:read',
];
const _salesBoss = [
  ..._salesDesk, 'pos:till:cash_move', 'pos:till:manage', 'sales:sale:edit','sales:order:update', 'sales:order:delete',
  'sales:customer:delete', 'purchases:purchase:create', 'purchases:purchase:confirm',
  'sales:payment:void', 'sales:sale:return',
];
const _labourBoss = [
  'labour:casual:read', 'labour:casual:mark', 'labour:casual:write', 'labour:casual:pay',
];
const _statutoryBoss = ['statutory:payroll:read', 'statutory:structure:write'];
const _timberView = ['timber:lot:read'];
const _timberBoss = [..._timberView, 'timber:lot:receive', 'timber:lot:move', 'timber:lot:issue', 'timber:master:write'];
const _floorView = ['items:item:read', 'attendance:record:read_own'];
const _productionBoss = [
  'production:job:create', 'production:job:read', 'production:job:assign', 'production:job:run',
  'bom:entry:read', 'items:item:read', 'attendance:record:read_own', 'items:cost:read',
  'items:item:write', 'items:stock:adjust', 'inventory:raw_material:read',
  'inventory:raw_material:write', 'inventory:raw_material:adjust',
  'inventory:stock_location:view', 'inventory:stock_location:transfer',
  'inventory:master:read', 'inventory:master:write', 'machines:machine:read',
  'machines:machine:write', 'machines:tool:view', 'machines:tool:manage',
];
const _achari = [
  'production:job:read', 'bom:entry:read', 'bom:entry:write', 'lab:part:read',
  'items:item:read', 'attendance:record:read_own', 'machines:tool:view',
];
const _labBoss = [
  'lab:part:read', 'lab:part:edit', 'scans:job:work', 'scans:job:process',
  'expenses:expense:write', 'assets:file:read', 'assets:file:read_all', 'assets:file:write',
];
const _artisan = ['lab:part:read', 'restoration:project:access', 'scans:job:work', 'assets:file:read'];
const _docsDesk = ['letters:quotation:issue', 'letters:order_confirmation:issue'];
const _docsBoss = [
  ..._docsDesk, 'letters:purchase_receipt:issue', 'letters:payslip:issue',
  'budgets:budget:read', 'reports:report:read', 'reports:dashboard:read',
];
const _peopleDesk = ['people:user:read'];
const _peopleBoss = [
  ..._peopleDesk, 'people:user:read_pay', 'people:user:id_card', 'comments:comment:review',
  'site:content:manage', 'site:stats:read', 'site:journal:write', 'people:signature:write',
];

/// The task board (backend: every built-in role except the accountant).
const _taskBoard = ['tasks:task:work'];

const builtinActions = <String, List<String>>{
  'owner': ['*'],
  'manager': [
    'finance:ledger:read', 'sales:estimate:read', 'sales:estimate:write', 'iam:role:read', 'iam:role:write', 'iam:user_role:assign',
    ..._taskBoard, ..._paymaster, ..._attendanceBoss, ..._salesBoss, ..._productionBoss, ..._labBoss,
    ..._docsBoss, ..._peopleBoss, ..._labourBoss, ..._timberBoss, ..._statutoryBoss,
    'leave:request:create', 'leave:request:approve', 'leave:request:read_all',
  ],
  // an outside accountant or CA: looks at everything about money, changes none of it
  'accountant': [
    'finance:ledger:read', 'finance:balance_sheet:read', 'reports:report:read', 'reports:dashboard:read',
    'budgets:budget:read', 'sales:sale:read', 'sales:order:read', 'sales:invoice:read', 'sales:credit_note:read',
    'sales:customer:read', 'sales:estimate:read', 'purchases:purchase:read', 'inventory:master:read',
    'items:item:read', 'items:cost:read', 'expenses:expense:read', 'payroll:summary:read',
    'payroll:records:read_all', 'statutory:payroll:read', 'demolition:building:read', 'labour:casual:read',
  ],
  'sales': [
    ..._taskBoard, ..._attendanceDesk, ..._salesDesk, ..._floorView, 'inventory:stock_location:view',
    ..._docsDesk, ..._peopleDesk,
  ],
  'achari': [..._taskBoard, ..._achari, ..._timberView],
  'worker': [..._taskBoard, ..._floorView, 'lab:part:read'],
  'artisan': [..._taskBoard, ..._floorView, ..._artisan],
};

/// Does [pattern] (with `*` for "anything") match [text]?
bool _glob(String pattern, String text) =>
    RegExp('^${pattern.split('*').map(RegExp.escape).join('.*')}\$').hasMatch(text);

/// May someone holding [granted] do [action]? A wildcard on either side matches, so
/// asking `payroll:*` means "any payroll action" (the same rule as the desktop's can()).
bool permits(Iterable<String> granted, String action) =>
    granted.any((p) => _glob(p, action) || _glob(action, p));
