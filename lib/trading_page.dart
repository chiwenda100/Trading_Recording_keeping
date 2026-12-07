import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth_service.dart';
import 'edge_page.dart';
import 'reports_page.dart';
import 'settings_page.dart';
import 'trading_analysis_page.dart';
import 'trading_service.dart';

class TradingPage extends StatefulWidget {
  const TradingPage({
    required this.user,
    required this.onSignOut,
    required this.isSigningOut,
    required this.onUserUpdated,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.appearanceError,
    this.signOutError,
    super.key,
  });

  final AuthUser user;
  final VoidCallback onSignOut;
  final bool isSigningOut;
  final ValueChanged<AuthUser> onUserUpdated;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode) onThemeModeChanged;
  final String? appearanceError;
  final String? signOutError;

  @override
  State<TradingPage> createState() => _TradingPageState();
}

class _TradingPageState extends State<TradingPage> {
  final _service = TradingService();
  final _accountNameController = TextEditingController(text: 'Main Account');
  final _startingBalanceController = TextEditingController();
  final _accountFormKey = GlobalKey<FormState>();
  final _tradeFormKey = GlobalKey<FormState>();
  final _assetController = TextEditingController();
  final _volumeController = TextEditingController();
  final _entryPriceController = TextEditingController();
  final _stopLossController = TextEditingController();
  final _takeProfitController = TextEditingController();
  final _pnlController = TextEditingController();

  TradingAccount? _account;
  List<TradingAccountSummary> _accounts = [];
  DateTime _tradeDate = DateTime.now();
  String _tradeType = 'Buy';
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAddingTrade = false;
  bool _isAccountListLoaded = false;
  int _selectedPage = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _accountNameController.dispose();
    _startingBalanceController.dispose();
    _assetController.dispose();
    _volumeController.dispose();
    _entryPriceController.dispose();
    _stopLossController.dispose();
    _takeProfitController.dispose();
    _pnlController.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts({int? preferredAccountId}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final accounts = await _service.loadAccounts();
      final currentId = preferredAccountId ?? _account?.id;
      final selected = accounts.where((account) => account.id == currentId);
      final accountId = selected.isNotEmpty
          ? selected.first.id
          : accounts.isEmpty
              ? null
              : accounts.first.id;
      final account =
          accountId == null ? null : await _service.loadAccount(accountId);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _account = account;
        _isAccountListLoaded = true;
        _isLoading = false;
      });
    } on TradingException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _selectAccount(int accountId) async {
    await _loadAccounts(preferredAccountId: accountId);
  }

  String? _validateAmount(
    String? value, {
    required String label,
    required bool allowNegative,
  }) {
    final text = value?.trim() ?? '';
    final pattern = allowNegative
        ? RegExp(r'^-?\d{1,18}(\.\d{1,2})?$')
        : RegExp(r'^\d{1,18}(\.\d{1,2})?$');
    final number = double.tryParse(text);
    if (!pattern.hasMatch(text) || number == null || !number.isFinite) {
      return 'Enter a valid $label (up to 2 decimal places).';
    }
    if (!allowNegative && number <= 0) {
      return '$label must be greater than zero.';
    }
    return null;
  }

  String? _validatePositiveNumber(String? value, String label) {
    final text = value?.trim() ?? '';
    final validFormat = RegExp(r'^\d{1,12}(\.\d{1,8})?$').hasMatch(text);
    final number = double.tryParse(text);
    if (!validFormat || number == null || !number.isFinite || number <= 0) {
      return 'Enter a valid $label greater than zero.';
    }
    return null;
  }

  Future<void> _saveStartingBalance() async {
    if (!_accountFormKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final created = await _service.createAccount(
        name: _accountNameController.text.trim(),
        startingBalance: _startingBalanceController.text.trim(),
      );
      if (!mounted) return;
      _accountNameController.text = 'Main Account';
      _startingBalanceController.clear();
      setState(() => _isSaving = false);
      await _loadAccounts(preferredAccountId: created.id);
    } on TradingException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isSaving = false;
      });
    }
  }

  Future<void> _promptNewAccount() async {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final balanceController = TextEditingController();
    (String, String)? values;
    try {
      values = await showDialog<(String, String)>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Add trading account'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Account name'),
                    validator: (value) {
                      final name = value?.trim() ?? '';
                      if (name.isEmpty) return 'Enter an account name.';
                      if (name.length > 100) return 'Use 100 characters or fewer.';
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: balanceController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Starting balance',
                      prefixText: 'USD  ',
                    ),
                    validator: (value) => _validateAmount(
                      value,
                      label: 'starting balance',
                      allowNegative: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(
                    dialogContext,
                    (nameController.text.trim(), balanceController.text.trim()),
                  );
                }
              },
              child: const Text('Create account'),
            ),
          ],
        ),
      );
    } finally {
      nameController.dispose();
      balanceController.dispose();
    }

    if (values == null || !mounted) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final created = await _service.createAccount(
        name: values.$1,
        startingBalance: values.$2,
      );
      if (!mounted) return;
      setState(() => _isSaving = false);
      await _loadAccounts(preferredAccountId: created.id);
    } on TradingException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isSaving = false;
      });
    }
  }

  Future<void> _saveTrade() async {
    if (!_tradeFormKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final account = await _service.addTrade(
        accountId: _account!.id,
        asset: _assetController.text.trim(),
        date: _dateForApi(_tradeDate),
        type: _tradeType,
        volume: _volumeController.text.trim(),
        entryPrice: _entryPriceController.text.trim(),
        stopLossPrice: _stopLossController.text.trim(),
        takeProfitPrice: _takeProfitController.text.trim(),
        realizedPnl: _pnlController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _account = account;
        _isSaving = false;
        _isAddingTrade = false;
      });
      _resetTradeForm();
    } on TradingException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isSaving = false;
      });
    }
  }

  void _resetTradeForm() {
    _assetController.clear();
    _volumeController.clear();
    _entryPriceController.clear();
    _stopLossController.clear();
    _takeProfitController.clear();
    _pnlController.clear();
    _tradeDate = DateTime.now();
    _tradeType = 'Buy';
  }

  String _dateForApi(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _formatUsd(double amount) => '\$${amount.abs().toStringAsFixed(2)}';

  Color _pnlColor(double pnl) {
    if (pnl < 0) return const Color(0xFFB42318);
    if (pnl > 0) return const Color(0xFF16845B);
    return Theme.of(context).colorScheme.onSurfaceVariant;
  }

  String _pnlLabel(double pnl) {
    if (pnl < 0) return 'Loss';
    if (pnl > 0) return 'Profit';
    return 'Breakeven';
  }

  String _pnlValue(double pnl) {
    if (pnl < 0) return '-${_formatUsd(pnl)}';
    if (pnl > 0) return '+${_formatUsd(pnl)}';
    return _formatUsd(pnl);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          switch (_selectedPage) {
            0 => 'Asset Record',
            1 => 'Trading Analysis',
            2 => 'Edge',
            3 => 'Reports',
            _ => 'Settings',
          },
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_account != null)
            PopupMenuButton<int>(
              tooltip: 'Switch account',
              onSelected: _selectAccount,
              itemBuilder: (context) => [
                for (final account in _accounts)
                  PopupMenuItem(
                    value: account.id,
                    child: Row(
                      children: [
                        Expanded(child: Text(account.name)),
                        if (account.id == _account!.id)
                          const Icon(Icons.check, size: 18),
                      ],
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.account_balance_wallet_outlined),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 130),
                      child: Text(
                        _account!.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          IconButton(
            tooltip: 'Refresh account',
            onPressed: _isLoading ? null : _loadAccounts,
            icon: const Icon(Icons.refresh),
          ),
          if (_account != null)
            IconButton(
              tooltip: 'Add account',
              onPressed: _isSaving ? null : _promptNewAccount,
              icon: const Icon(Icons.add_business_outlined),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: widget.isSigningOut ? null : widget.onSignOut,
              icon: widget.isSigningOut
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : !_isAccountListLoaded
              ? _buildAccountLoadError()
              : _account == null
                  ? _buildAccountSetup()
                  : switch (_selectedPage) {
                      0 => _buildAssetRecordPage(),
                      1 => TradingAnalysisPage(
                          key: ValueKey('analysis-${_account!.id}'),
                          accountId: _account!.id,
                          trades: _account!.trades,
                        ),
                      2 => EdgePage(
                          key: ValueKey('edge-${_account!.id}'),
                          accountId: _account!.id,
                        ),
                      3 => ReportsPage(
                          key: ValueKey('reports-${_account!.id}'),
                          accountId: _account!.id,
                          accountName: _account!.name,
                        ),
                      _ => SettingsPage(
                          user: widget.user,
                          themeMode: widget.themeMode,
                          appearanceError: widget.appearanceError,
                          onThemeModeChanged: widget.onThemeModeChanged,
                          onUserUpdated: widget.onUserUpdated,
                        ),
                    },
      bottomNavigationBar: _account == null || !_isAccountListLoaded
          ? null
          : NavigationBar(
              selectedIndex: _selectedPage,
              onDestinationSelected: (index) {
                setState(() {
                  _selectedPage = index;
                  _error = null;
                });
                if (index == 0) _loadAccounts();
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(Icons.receipt_long),
                  label: 'Assets',
                ),
                NavigationDestination(
                  icon: Icon(Icons.candlestick_chart_outlined),
                  selectedIcon: Icon(Icons.candlestick_chart),
                  label: 'Analysis',
                ),
                NavigationDestination(
                  icon: Icon(Icons.insights_outlined),
                  selectedIcon: Icon(Icons.insights),
                  label: 'Edge',
                ),
                NavigationDestination(
                  icon: Icon(Icons.assessment_outlined),
                  selectedIcon: Icon(Icons.assessment),
                  label: 'Reports',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: 'Settings',
                ),
              ],
            ),
    );
  }

  Widget _buildAccountLoadError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildError(_error ?? 'Unable to load trading accounts.'),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadAccounts,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAccountSetup() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _buildHeading(),
            if (_error != null) ...[
              const SizedBox(height: 18),
              _buildError(_error!),
            ],
            if (widget.signOutError != null) ...[
              const SizedBox(height: 18),
              _buildError(widget.signOutError!),
            ],
            const SizedBox(height: 24),
            _buildStartingBalanceForm(),
          ],
        ),
      ),
    );
  }

  Widget _buildAssetRecordPage() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _buildHeading(),
            if (_error != null) ...[
              const SizedBox(height: 18),
              _buildError(_error!),
            ],
            if (widget.signOutError != null) ...[
              const SizedBox(height: 18),
              _buildError(widget.signOutError!),
            ],
            const SizedBox(height: 24),
            _buildBalanceSummary(_account!),
            const SizedBox(height: 24),
            if (_isAddingTrade)
              _buildTradeForm()
            else
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => setState(() {
                    _error = null;
                    _isAddingTrade = true;
                  }),
                  icon: const Icon(Icons.add),
                  label: const Text('Record a trade'),
                ),
              ),
            const SizedBox(height: 20),
            _buildTradeHistory(_account!),
          ],
        ),
      ),
    );
  }

  Widget _buildHeading() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hello, ${widget.user.name}',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          _account == null
              ? 'Set your account balance to get started.'
              : 'Your account and trade performance at a glance.',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildError(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    );
  }

  Widget _buildStartingBalanceForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _accountFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Create your first trading account',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Give the account a name and starting balance. New accounts '
                  'use USD and keep trades, analyses, and deposits separate.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                TextFormField(
                  controller: _accountNameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Account name'),
                  validator: (value) {
                    final name = value?.trim() ?? '';
                    if (name.isEmpty) return 'Enter an account name.';
                    if (name.length > 100) return 'Use 100 characters or fewer.';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _startingBalanceController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Starting balance',
                    prefixText: 'USD  ',
                  ),
                  validator: (value) => _validateAmount(
                    value,
                    label: 'starting balance',
                    allowNegative: false,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _isSaving ? null : _saveStartingBalance,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Create account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBalanceSummary(TradingAccount account) {
    final netPnl = account.balance - account.startingBalance;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        final cards = [
          _summaryCard(
            label: 'Current balance',
            value: _formatUsd(account.balance),
            color: Theme.of(context).colorScheme.primary,
            icon: Icons.account_balance_wallet_outlined,
          ),
          _summaryCard(
            label: 'Starting balance',
            value: _formatUsd(account.startingBalance),
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            icon: Icons.savings_outlined,
          ),
          _summaryCard(
            label: 'Net profit / loss',
            value: '${netPnl > 0 ? '+' : netPnl < 0 ? '-' : ''}'
                '${_formatUsd(netPnl)}',
            color: _pnlColor(netPnl),
            icon: Icons.show_chart,
          ),
        ];
        if (compact) {
          return Column(
            children: [
              for (final card in cards) ...[
                card,
                const SizedBox(height: 12),
              ],
            ],
          );
        }
        return Row(
          children: [
            for (var index = 0; index < cards.length; index++) ...[
              Expanded(child: cards[index]),
              if (index < cards.length - 1) const SizedBox(width: 16),
            ],
          ],
        );
      },
    );
  }

  Widget _summaryCard({
    required String label,
    required String value,
    required Color color,
    required IconData icon,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    value,
                    style: TextStyle(
                      color: color,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTradeForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _tradeFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Record a trade',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900
                      ? 4
                      : constraints.maxWidth >= 560
                          ? 2
                          : 1;
                  final gap = 16.0;
                  final fieldWidth =
                      (constraints.maxWidth - (columns - 1) * gap) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 16,
                    children: [
                      SizedBox(width: fieldWidth, child: _buildAssetField()),
                      SizedBox(width: fieldWidth, child: _buildDateField()),
                      SizedBox(width: fieldWidth, child: _buildTypeField()),
                      SizedBox(width: fieldWidth, child: _buildVolumeField()),
                      SizedBox(width: fieldWidth, child: _buildEntryField()),
                      SizedBox(width: fieldWidth, child: _buildStopLossField()),
                      SizedBox(width: fieldWidth, child: _buildTakeProfitField()),
                      SizedBox(width: fieldWidth, child: _buildPnlField()),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _isSaving ? null : _saveTrade,
                    child: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save trade'),
                  ),
                  OutlinedButton(
                    onPressed: _isSaving
                        ? null
                        : () {
                            _resetTradeForm();
                            setState(() {
                              _error = null;
                              _isAddingTrade = false;
                            });
                          },
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAssetField() {
    return TextFormField(
      controller: _assetController,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.next,
      decoration: const InputDecoration(
        labelText: 'Asset',
        hintText: 'e.g. EUR/USD',
      ),
      validator: (value) {
        final asset = value?.trim() ?? '';
        if (asset.isEmpty) return 'Enter an asset.';
        if (asset.length > 100) return 'Asset name is too long.';
        return null;
      },
    );
  }

  Widget _buildDateField() {
    return InkWell(
      onTap: _isSaving ? null : _chooseDate,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Date',
          prefixIcon: Icon(Icons.calendar_today_outlined),
        ),
        child: Text(_formatDate(_tradeDate)),
      ),
    );
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _tradeDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) {
      setState(() => _tradeDate = date);
    }
  }

  Widget _buildTypeField() {
    return DropdownButtonFormField<String>(
      initialValue: _tradeType,
      decoration: const InputDecoration(
        labelText: 'Type',
        prefixIcon: Icon(Icons.swap_horiz),
      ),
      items: const [
        DropdownMenuItem(value: 'Buy', child: Text('Buy')),
        DropdownMenuItem(value: 'Sell', child: Text('Sell')),
      ],
      onChanged: _isSaving
          ? null
          : (value) {
              if (value != null) setState(() => _tradeType = value);
            },
    );
  }

  Widget _buildVolumeField() => _positiveNumberField(
        controller: _volumeController,
        label: 'Volume',
        validatorLabel: 'volume',
      );

  Widget _buildEntryField() => _positiveNumberField(
        controller: _entryPriceController,
        label: 'Entry price',
        validatorLabel: 'entry price',
      );

  Widget _buildStopLossField() => _positiveNumberField(
        controller: _stopLossController,
        label: 'Stop loss price',
        validatorLabel: 'stop loss price',
      );

  Widget _buildTakeProfitField() => _positiveNumberField(
        controller: _takeProfitController,
        label: 'Take profit price',
        validatorLabel: 'take profit price',
      );

  Widget _positiveNumberField({
    required TextEditingController controller,
    required String label,
    required String validatorLabel,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(labelText: label),
      validator: (value) => _validatePositiveNumber(value, validatorLabel),
    );
  }

  Widget _buildPnlField() {
    return TextFormField(
      controller: _pnlController,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      decoration: const InputDecoration(
        labelText: 'Realized profit / loss',
        prefixText: 'USD  ',
        helperText: 'Use a minus sign for a loss; enter 0 for breakeven.',
      ),
      validator: (value) => _validateAmount(
        value,
        label: 'realized profit/loss',
        allowNegative: true,
      ),
    );
  }

  Widget _buildTradeHistory(TradingAccount account) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Trade history',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const SizedBox(height: 14),
            if (account.trades.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 24),
                child: Text(
                  'No trades recorded yet. Select “Record a trade” to add your first one.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('DATE')),
                        DataColumn(label: Text('ASSET')),
                        DataColumn(label: Text('TYPE')),
                        DataColumn(label: Text('VOLUME')),
                        DataColumn(label: Text('ENTRY')),
                        DataColumn(label: Text('STOP LOSS')),
                        DataColumn(label: Text('TAKE PROFIT')),
                        DataColumn(label: Text('PROFIT STATUS')),
                      ],
                      rows: account.trades.map(_buildTradeRow).toList(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  DataRow _buildTradeRow(TradeRecord trade) {
    final color = _pnlColor(trade.realizedPnl);
    return DataRow(
      cells: [
        DataCell(Text(_formatDate(trade.date))),
        DataCell(
          Text(trade.asset, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        DataCell(Text(trade.type)),
        DataCell(Text(trade.volume.toString())),
        DataCell(Text(trade.entryPrice.toString())),
        DataCell(Text(trade.stopLossPrice.toString())),
        DataCell(Text(trade.takeProfitPrice.toString())),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _pnlLabel(trade.realizedPnl),
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
              Text(
                _pnlValue(trade.realizedPnl),
                style: TextStyle(color: color),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
