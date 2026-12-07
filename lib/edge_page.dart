import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'edge_service.dart';
import 'trading_service.dart';

class EdgePage extends StatefulWidget {
  const EdgePage({required this.accountId, super.key});

  final int accountId;

  @override
  State<EdgePage> createState() => _EdgePageState();
}

class _EdgePageState extends State<EdgePage> {
  final _service = EdgeService();
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  EdgeDashboard? _dashboard;
  DateTime _movementDate = DateTime.now();
  String _movementType = 'Deposit';
  bool _isLoading = true;
  bool _isSaving = false;
  bool _showMovementForm = false;
  String? _error;

  static const _green = Color(0xFF16845B);
  static const _red = Color(0xFFB42318);
  Color get _navy => Theme.of(context).colorScheme.primary;
  Color get _grey => Theme.of(context).colorScheme.onSurfaceVariant;
  static const _chartColors = [
    Color(0xFF3569B0),
    Color(0xFF16845B),
    Color(0xFF7C5CFC),
    Color(0xFFDF8B17),
    Color(0xFF1597A5),
    Color(0xFFCF4B7B),
  ];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final dashboard = await _service.loadDashboard(widget.accountId);
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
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

  Future<void> _saveCashMovement() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await _service.recordCashMovement(
        accountId: widget.accountId,
        type: _movementType,
        amount: _amountController.text.trim(),
        date: _dateForApi(_movementDate),
        note: _noteController.text.trim(),
      );
      if (!mounted) return;
      _amountController.clear();
      _noteController.clear();
      setState(() {
        _movementDate = DateTime.now();
        _movementType = 'Deposit';
        _showMovementForm = false;
        _isSaving = false;
      });
      await _loadDashboard();
    } on TradingException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isSaving = false;
      });
    }
  }

  String? _validateAmount(String? value) {
    final amount = value?.trim() ?? '';
    final number = double.tryParse(amount);
    if (!RegExp(r'^\d{1,18}(\.\d{1,2})?$').hasMatch(amount) ||
        number == null ||
        !number.isFinite ||
        number <= 0) {
      return 'Enter a positive amount with up to 2 decimal places.';
    }
    return null;
  }

  String _dateForApi(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _formatUsd(double amount) => '\$${amount.abs().toStringAsFixed(2)}';

  String _formatSignedUsd(double amount) {
    if (amount < 0) return '-${_formatUsd(amount)}';
    if (amount > 0) return '+${_formatUsd(amount)}';
    return _formatUsd(amount);
  }

  String _monthLabel(String period) {
    final date = DateTime.tryParse('$period-01');
    if (date == null) return period;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return "${months[date.month - 1]} '${date.year.toString().substring(2)}";
  }

  Color _pnlColor(double pnl) {
    if (pnl < 0) return _red;
    if (pnl > 0) return _green;
    return _grey;
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _movementDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) {
      setState(() => _movementDate = date);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final dashboard = _dashboard;
    if (dashboard == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildError(_error ?? 'Unable to load your trading progress.'),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadDashboard,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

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
            const SizedBox(height: 24),
            _buildSummaryCards(dashboard),
            const SizedBox(height: 20),
            if (_showMovementForm) _buildMovementForm(),
            if (!_showMovementForm)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => setState(() {
                    _error = null;
                    _showMovementForm = true;
                  }),
                  icon: const Icon(Icons.add_card),
                  label: const Text('Record deposit or withdrawal'),
                ),
              ),
            const SizedBox(height: 20),
            _buildCharts(dashboard),
            const SizedBox(height: 20),
            _buildCashMovementHistory(dashboard.cashMovements),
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
          'Edge',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: _navy,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          'Track trading performance separately from money added to or removed from your account.',
          style: TextStyle(color: _grey),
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

  Widget _buildSummaryCards(EdgeDashboard dashboard) {
    final metrics = dashboard.metrics;
    final cards = [
      _summaryCard(
        'Current balance',
        _formatUsd(dashboard.balance),
        _navy,
        Icons.account_balance_wallet_outlined,
      ),
      _summaryCard(
        'Trading P/L',
        _formatSignedUsd(metrics.netPnl),
        _pnlColor(metrics.netPnl),
        Icons.show_chart,
      ),
      _summaryCard(
        'Trading edge · expectancy',
        '${_formatSignedUsd(metrics.expectancy)} / trade',
        _pnlColor(metrics.expectancy),
        Icons.insights_outlined,
      ),
      _summaryCard(
        'Win rate',
        '${metrics.winRate.toStringAsFixed(1)}%',
        _navy,
        Icons.track_changes_outlined,
      ),
      _summaryCard(
        'Total deposits',
        _formatUsd(dashboard.totalDeposits),
        _green,
        Icons.south_west,
      ),
      _summaryCard(
        'Total withdrawals',
        _formatUsd(dashboard.totalWithdrawals),
        _red,
        Icons.north_east,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000
            ? 3
            : constraints.maxWidth >= 620
                ? 2
                : 1;
        const gap = 14.0;
        final width =
            (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }

  Widget _summaryCard(
    String label,
    String value,
    Color color,
    IconData icon,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(color: _grey)),
                  const SizedBox(height: 6),
                  Text(
                    value,
                    style: TextStyle(
                      color: color,
                      fontSize: 20,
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

  Widget _buildMovementForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Record cash movement',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900
                      ? 4
                      : constraints.maxWidth >= 580
                          ? 2
                          : 1;
                  const gap = 14.0;
                  final width =
                      (constraints.maxWidth - (columns - 1) * gap) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 14,
                    children: [
                      SizedBox(width: width, child: _movementTypeField()),
                      SizedBox(width: width, child: _movementDateField()),
                      SizedBox(width: width, child: _amountField()),
                      SizedBox(width: width, child: _noteField()),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _isSaving ? null : _saveCashMovement,
                    child: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save movement'),
                  ),
                  OutlinedButton(
                    onPressed: _isSaving
                        ? null
                        : () {
                            _amountController.clear();
                            _noteController.clear();
                            setState(() {
                              _error = null;
                              _showMovementForm = false;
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

  Widget _movementTypeField() {
    return DropdownButtonFormField<String>(
      initialValue: _movementType,
      decoration: const InputDecoration(
        labelText: 'Movement type',
        prefixIcon: Icon(Icons.swap_vert),
      ),
      items: const [
        DropdownMenuItem(value: 'Deposit', child: Text('Deposit')),
        DropdownMenuItem(value: 'Withdrawal', child: Text('Withdrawal')),
      ],
      onChanged: _isSaving
          ? null
          : (value) {
              if (value != null) setState(() => _movementType = value);
            },
    );
  }

  Widget _movementDateField() {
    return InkWell(
      onTap: _isSaving ? null : _chooseDate,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Date',
          prefixIcon: Icon(Icons.calendar_today_outlined),
        ),
        child: Text(_formatDate(_movementDate)),
      ),
    );
  }

  Widget _amountField() {
    return TextFormField(
      controller: _amountController,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
      ],
      decoration: const InputDecoration(
        labelText: 'Amount',
        prefixText: 'USD  ',
      ),
      validator: _validateAmount,
    );
  }

  Widget _noteField() {
    return TextFormField(
      controller: _noteController,
      textCapitalization: TextCapitalization.sentences,
      maxLength: 255,
      decoration: const InputDecoration(
        labelText: 'Note (optional)',
        hintText: 'e.g. Monthly account funding',
      ),
    );
  }

  Widget _buildCharts(EdgeDashboard dashboard) {
    final metrics = dashboard.metrics;
    final charts = [
      _chartCard(
        title: 'Trading progress',
        subtitle: 'Cumulative realized P/L, excluding deposits and withdrawals',
        child: _buildProgressChart(dashboard.progress),
      ),
      _chartCard(
        title: 'Deposits',
        subtitle: 'Monthly amounts, including the opening balance',
        child: _buildAmountChart(
          dashboard.depositsByMonth,
          color: _green,
          emptyText: 'No deposits recorded.',
        ),
      ),
      _chartCard(
        title: 'Withdrawals',
        subtitle: 'Monthly withdrawal amounts',
        child: _buildAmountChart(
          dashboard.withdrawalsByMonth,
          color: _red,
          emptyText: 'No withdrawals recorded.',
        ),
      ),
      _chartCard(
        title: 'Assets traded',
        subtitle: 'Share of recorded trades by asset',
        child: _buildAssetsChart(dashboard.assets),
      ),
      _chartCard(
        title: 'Win and loss record',
        subtitle: 'Number of trades by realized result',
        child: _buildOutcomesChart(metrics),
      ),
      _chartCard(
        title: 'Edge statistics',
        subtitle: 'Expectancy is average realized P/L per trade',
        child: _buildEdgeStatistics(metrics),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000 ? 2 : 1;
        const gap = 16.0;
        final width =
            (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final chart in charts) SizedBox(width: width, child: chart),
          ],
        );
      },
    );
  }

  Widget _chartCard({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: _navy,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(color: _grey, fontSize: 12),
            ),
            const SizedBox(height: 16),
            SizedBox(height: 250, child: child),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressChart(List<ProgressPoint> points) {
    if (points.isEmpty) return _emptyChart('Record a trade to view progress.');

    final values = points.map((point) => point.cumulativePnl).toList();
    var minY = math.min(0.0, values.reduce(math.min));
    var maxY = math.max(0.0, values.reduce(math.max));
    if (minY == maxY) {
      minY -= 1;
      maxY += 1;
    } else {
      final padding = (maxY - minY) * 0.1;
      minY -= padding;
      maxY += padding;
    }
    final maxX = math.max(1, points.length - 1).toDouble();
    final interval = math.max(1, (points.length / 5).ceil()).toDouble();

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 58,
              interval: (maxY - minY) / 4,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  '\$${value.toStringAsFixed(0)}',
                  style: TextStyle(fontSize: 10, color: _grey),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: interval,
              reservedSize: 34,
              getTitlesWidget: (value, meta) {
                final index = value.round();
                if (index < 0 || index >= points.length) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    _monthLabel(points[index].period),
                    style: TextStyle(fontSize: 10, color: _grey),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            isCurved: true,
            color: _navy,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: _navy.withValues(alpha: 0.1),
            ),
            spots: [
              for (var index = 0; index < points.length; index++)
                FlSpot(index.toDouble(), points[index].cumulativePnl),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAmountChart(
    List<MonthlyAmount> amounts, {
    required Color color,
    required String emptyText,
  }) {
    if (amounts.isEmpty) return _emptyChart(emptyText);
    final maxAmount = amounts.map((item) => item.amount).reduce(math.max);
    final interval = math.max(1, (amounts.length / 5).ceil()).toDouble();
    return BarChart(
      BarChartData(
        maxY: maxAmount > 0 ? maxAmount * 1.18 : 1,
        minY: 0,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => _navy,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              if (groupIndex >= amounts.length) return null;
              return BarTooltipItem(
                '${_monthLabel(amounts[groupIndex].period)}\n'
                '${_formatUsd(amounts[groupIndex].amount)}',
                const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 58,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  '\$${value.toStringAsFixed(0)}',
                  style: TextStyle(fontSize: 10, color: _grey),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: interval,
              reservedSize: 34,
              getTitlesWidget: (value, meta) {
                final index = value.round();
                if (index < 0 || index >= amounts.length) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    _monthLabel(amounts[index].period),
                    style: TextStyle(fontSize: 10, color: _grey),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var index = 0; index < amounts.length; index++)
            BarChartGroupData(
              x: index,
              barRods: [
                BarChartRodData(
                  toY: amounts[index].amount,
                  color: color,
                  width: math.min(18.0, 320.0 / amounts.length),
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildAssetsChart(List<AssetPerformance> assets) {
    if (assets.isEmpty) return _emptyChart('Record trades to see assets here.');
    final sections = [
      for (var index = 0; index < assets.length; index++)
        PieChartSectionData(
          value: assets[index].tradeCount.toDouble(),
          color: _chartColors[index % _chartColors.length],
          title: '',
          radius: 64,
        ),
    ];
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: PieChart(
            PieChartData(
              sections: sections,
              centerSpaceRadius: 42,
              sectionsSpace: 2,
              borderData: FlBorderData(show: false),
            ),
          ),
        ),
        Expanded(
          flex: 6,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: assets.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final asset = assets[index];
              return Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _chartColors[index % _chartColors.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      asset.asset,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text('${asset.tradeCount}'),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOutcomesChart(EdgeMetrics metrics) {
    final results = [
      ('Wins', metrics.wins, _green),
      ('Losses', metrics.losses, _red),
      ('Breakeven', metrics.breakeven, _grey),
    ];
    final maxCount = results.map((item) => item.$2).reduce(
          (left, right) => left > right ? left : right,
        );
    final interval = maxCount > 4 ? (maxCount / 4).ceilToDouble() : 1.0;
    return BarChart(
      BarChartData(
        maxY: math.max(1, maxCount.toDouble() * 1.2),
        minY: 0,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => _navy,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              if (groupIndex >= results.length) return null;
              return BarTooltipItem(
                '${results[groupIndex].$1}: ${results[groupIndex].$2}',
                const TextStyle(color: Colors.white),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 36,
              interval: interval,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  value.toInt().toString(),
                  style: TextStyle(fontSize: 10, color: _grey),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= results.length) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    results[index].$1,
                    style: TextStyle(fontSize: 10, color: _grey),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var index = 0; index < results.length; index++)
            BarChartGroupData(
              x: index,
              barRods: [
                BarChartRodData(
                  toY: results[index].$2.toDouble(),
                  color: results[index].$3,
                  width: 28,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildEdgeStatistics(EdgeMetrics metrics) {
    final profitFactor = metrics.profitFactor == null
        ? 'No losses'
        : metrics.profitFactor!.toStringAsFixed(2);
    final statistics = [
      ('Trades', '${metrics.tradeCount}', _navy),
      ('Average win', _formatUsd(metrics.averageWin), _green),
      ('Average loss', '-${_formatUsd(metrics.averageLoss)}', _red),
      ('Profit factor', profitFactor, _navy),
    ];
    return Column(
      children: [
        for (final (label, value, color) in statistics)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: TextStyle(color: _grey)),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _emptyChart(String message) {
    return Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: _grey),
      ),
    );
  }

  Widget _buildCashMovementHistory(List<CashMovement> movements) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Deposit and withdrawal history',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const SizedBox(height: 12),
            if (movements.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 24),
                child: Text(
                  'No deposits or withdrawals recorded.',
                  style: TextStyle(color: _grey),
                ),
              )
            else
              for (var index = 0; index < movements.length; index++) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 20, endIndent: 20),
                _cashMovementRow(movements[index]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _cashMovementRow(CashMovement movement) {
    final isWithdrawal = movement.type == 'Withdrawal';
    final color = isWithdrawal ? _red : _green;
    final label = movement.type == 'Opening deposit'
        ? 'Opening deposit'
        : movement.type;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      child: Row(
        children: [
          Icon(
            isWithdrawal ? Icons.north_east : Icons.south_west,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  '${_formatDate(movement.date)}'
                  '${movement.note == null || movement.note!.isEmpty ? '' : ' · ${movement.note}'}',
                  style: TextStyle(color: _grey, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            '${isWithdrawal ? '-' : '+'}${_formatUsd(movement.amount)}',
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
