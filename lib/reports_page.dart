import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'reports_service.dart';
import 'trading_service.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({
    required this.accountId,
    required this.accountName,
    super.key,
  });

  final int accountId;
  final String accountName;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  final _service = ReportsService();
  late DateTime _from;
  DateTime _to = DateTime.now();
  TradingReport? _report;
  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _from = DateTime(2000);
    _loadReport();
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

  Future<void> _loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final report = await _service.loadReport(
        accountId: widget.accountId,
        from: _dateForApi(_from),
        to: _dateForApi(_to),
      );
      if (!mounted) return;
      setState(() {
        _report = report;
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

  Future<void> _chooseDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _from, end: _to),
      helpText: 'Choose report date range',
    );
    if (range == null || !mounted) return;
    setState(() {
      _from = range.start;
      _to = range.end;
    });
    await _loadReport();
  }

  Color _resultColor(double pnl) {
    if (pnl < 0) return const Color(0xFFB42318);
    if (pnl > 0) return const Color(0xFF16845B);
    return Theme.of(context).colorScheme.onSurfaceVariant;
  }

  String _resultLabel(double pnl) {
    if (pnl < 0) return 'Loss';
    if (pnl > 0) return 'Profit';
    return 'Breakeven';
  }

  Future<void> _exportCsv() async {
    final report = _report;
    if (report == null) return;
    setState(() {
      _isExporting = true;
      _error = null;
    });
    final rows = <List<String>>[
      ['Trading report', _csvCell(report.accountName, protectFormula: true)],
      [
        'Date range',
        '${_dateForApi(report.from)} to ${_dateForApi(report.to)}',
      ],
      [],
      ['Performance summary', 'Value'],
      ['Trades', '${report.summary.tradeCount}'],
      ['Wins', '${report.summary.wins}'],
      ['Losses', '${report.summary.losses}'],
      ['Breakeven', '${report.summary.breakeven}'],
      ['Net P/L (USD)', report.summary.netPnl.toStringAsFixed(2)],
      ['Expectancy (USD/trade)', report.summary.expectancy.toStringAsFixed(2)],
      ['Win rate (%)', report.summary.winRate.toStringAsFixed(2)],
      [],
      ['Progress period', 'Cumulative P/L (USD)'],
      for (final point in report.progress)
        [point.period, point.cumulativePnl.toStringAsFixed(2)],
      [],
      ['Asset', 'Trades', 'Wins', 'Losses', 'Breakeven', 'Net P/L (USD)'],
      for (final asset in report.assets)
        [
          _csvCell(asset.asset, protectFormula: true),
          '${asset.tradeCount}',
          '${asset.wins}',
          '${asset.losses}',
          '${asset.breakeven}',
          asset.netPnl.toStringAsFixed(2),
        ],
      [],
      [
        'Date',
        'Asset',
        'Type',
        'Volume',
        'Entry',
        'Stop loss',
        'Take profit',
        'Result',
        'Realized P/L (USD)',
      ],
      for (final trade in report.trades)
        [
          _dateForApi(trade.date),
          _csvCell(trade.asset, protectFormula: true),
          _csvCell(trade.type, protectFormula: true),
          trade.volume.toString(),
          trade.entryPrice.toString(),
          trade.stopLossPrice.toString(),
          trade.takeProfitPrice.toString(),
          _resultLabel(trade.realizedPnl),
          trade.realizedPnl.toStringAsFixed(2),
        ],
    ];
    final csv = '\uFEFF${rows.map((row) => row.join(',')).join('\r\n')}';
    try {
      final saved = await FilePicker.saveFile(
        fileName: 'trading_report.csv',
        mimeType: 'text/csv',
        allowedExtensions: const ['csv'],
        bytes: Uint8List.fromList(utf8.encode(csv)),
        dialogTitle: 'Save trading report',
      );
      if (!mounted) return;
      setState(() => _isExporting = false);
      if (saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('CSV report download started.')),
        );
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _error =
            'Unable to save the CSV report: ${error.message ?? error.code}';
      });
    }
  }

  String _csvCell(String value, {bool protectFormula = false}) {
    final safeValue =
        protectFormula && RegExp(r'^[=+\-@]').hasMatch(value.trimLeft())
        ? "'$value"
        : value;
    return '"${safeValue.replaceAll('"', '""')}"';
  }

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null) return;
    setState(() {
      _isExporting = true;
      _error = null;
    });
    try {
      final document = pw.Document();
      final tradeRows = report.trades
          .map(
            (trade) => [
              _dateForApi(trade.date),
              trade.asset,
              trade.type,
              trade.volume.toString(),
              _resultLabel(trade.realizedPnl),
              _formatSignedUsd(trade.realizedPnl),
            ],
          )
          .toList();
      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (context) => [
            pw.Header(
              level: 0,
              child: pw.Text('Trading report - ${report.accountName}'),
            ),
            pw.Text(
              'Date range: ${_dateForApi(report.from)} to ${_dateForApi(report.to)}',
            ),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: const ['Metric', 'Value'],
              data: [
                ['Trades', '${report.summary.tradeCount}'],
                ['Wins', '${report.summary.wins}'],
                ['Losses', '${report.summary.losses}'],
                ['Breakeven', '${report.summary.breakeven}'],
                ['Net P/L', _formatSignedUsd(report.summary.netPnl)],
                [
                  'Expectancy per trade',
                  _formatSignedUsd(report.summary.expectancy),
                ],
                ['Win rate', '${report.summary.winRate.toStringAsFixed(2)}%'],
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Text(
              'Monthly cumulative trading progress',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: const ['Period', 'Cumulative P/L'],
              data: [
                for (final point in report.progress)
                  [point.period, _formatSignedUsd(point.cumulativePnl)],
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Text(
              'Results by asset',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Asset',
                'Trades',
                'Wins',
                'Losses',
                'Breakeven',
                'P/L',
              ],
              data: [
                for (final asset in report.assets)
                  [
                    asset.asset,
                    '${asset.tradeCount}',
                    '${asset.wins}',
                    '${asset.losses}',
                    '${asset.breakeven}',
                    _formatSignedUsd(asset.netPnl),
                  ],
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Text(
              'Trade results',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Date',
                'Asset',
                'Type',
                'Volume',
                'Result',
                'P/L',
              ],
              data: tradeRows,
              headerStyle: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
        ),
      );
      final bytes = await document.save();
      final printed = await Printing.layoutPdf(
        name: 'trading_report.pdf',
        onLayout: (_) async => bytes,
      );
      if (!mounted) return;
      setState(() => _isExporting = false);
      if (!printed) {
        setState(() => _error = 'The PDF report was not opened for printing.');
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _error =
            'Unable to create the PDF report: ${error.message ?? error.code}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Reports',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Review ${widget.accountName} performance and export trade results.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _isLoading ? null : _chooseDateRange,
                  icon: const Icon(Icons.date_range),
                  label: Text('${_formatDate(_from)} - ${_formatDate(_to)}'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _isLoading ? null : _loadReport,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
                OutlinedButton.icon(
                  onPressed: report == null || _isLoading || _isExporting
                      ? null
                      : _exportCsv,
                  icon: const Icon(Icons.table_view_outlined),
                  label: const Text('Export CSV'),
                ),
                OutlinedButton.icon(
                  onPressed: report == null || _isLoading || _isExporting
                      ? null
                      : _exportPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Export PDF'),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              _messageCard(_error!),
            ],
            if (_isLoading) ...[
              const SizedBox(height: 24),
              const LinearProgressIndicator(),
            ] else if (report != null) ...[
              const SizedBox(height: 20),
              _summaryCards(report.summary),
              const SizedBox(height: 18),
              _progressCard(report.progress),
              const SizedBox(height: 18),
              _assetResults(report.assets),
              const SizedBox(height: 18),
              _tradeResults(report.trades),
            ],
          ],
        ),
      ),
    );
  }

  Widget _messageCard(String message) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(message, style: TextStyle(color: colors.onErrorContainer)),
    );
  }

  Widget _summaryCards(ReportSummary summary) {
    final cards = [
      ('Trades', '${summary.tradeCount}', Icons.receipt_long_outlined),
      ('Net P/L', _formatSignedUsd(summary.netPnl), Icons.show_chart),
      (
        'Expectancy',
        '${_formatSignedUsd(summary.expectancy)} / trade',
        Icons.insights_outlined,
      ),
      (
        'Win rate',
        '${summary.winRate.toStringAsFixed(1)}%',
        Icons.track_changes,
      ),
      ('Wins', '${summary.wins}', Icons.trending_up),
      ('Losses', '${summary.losses}', Icons.trending_down),
      ('Breakeven', '${summary.breakeven}', Icons.horizontal_rule),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000
            ? 4
            : constraints.maxWidth >= 620
            ? 2
            : 1;
        const gap = 12.0;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (label, value, icon) in cards)
              SizedBox(
                width: width,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                value,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 17,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _progressCard(List<ReportProgress> points) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Trading progress',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Cumulative realized P/L, excluding deposits and withdrawals.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 260,
              child: points.isEmpty
                  ? Center(
                      child: Text(
                        'No trade progress in this date range.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : _progressChart(points),
            ),
          ],
        ),
      ),
    );
  }

  Widget _progressChart(List<ReportProgress> points) {
    final values = points.map((point) => point.cumulativePnl).toList();
    var minY = values.reduce((left, right) => left < right ? left : right);
    var maxY = values.reduce((left, right) => left > right ? left : right);
    if (minY == maxY) {
      minY -= 1;
      maxY += 1;
    } else {
      final padding = (maxY - minY) * 0.1;
      minY -= padding;
      maxY += padding;
    }
    final color = Theme.of(context).colorScheme.primary;
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: (points.length - 1).clamp(1, points.length).toDouble(),
        minY: minY,
        maxY: maxY,
        borderData: FlBorderData(show: false),
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        titlesData: const FlTitlesData(
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        lineBarsData: [
          LineChartBarData(
            color: color,
            barWidth: 3,
            isCurved: true,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: color.withValues(alpha: 0.12),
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

  Widget _assetResults(List<ReportAsset> assets) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Results by asset',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (assets.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No assets traded in this date range.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('ASSET')),
                    DataColumn(label: Text('TRADES')),
                    DataColumn(label: Text('WINS')),
                    DataColumn(label: Text('LOSSES')),
                    DataColumn(label: Text('BREAKEVEN')),
                    DataColumn(label: Text('NET P/L')),
                  ],
                  rows: [
                    for (final asset in assets)
                      DataRow(
                        cells: [
                          DataCell(Text(asset.asset)),
                          DataCell(Text('${asset.tradeCount}')),
                          DataCell(Text('${asset.wins}')),
                          DataCell(Text('${asset.losses}')),
                          DataCell(Text('${asset.breakeven}')),
                          DataCell(
                            Text(
                              _formatSignedUsd(asset.netPnl),
                              style: TextStyle(
                                color: _resultColor(asset.netPnl),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tradeResults(List<TradeRecord> trades) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Trade results',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (trades.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No trades recorded in this date range.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('DATE')),
                    DataColumn(label: Text('ASSET')),
                    DataColumn(label: Text('TYPE')),
                    DataColumn(label: Text('VOLUME')),
                    DataColumn(label: Text('RESULT')),
                    DataColumn(label: Text('REALIZED P/L')),
                  ],
                  rows: [
                    for (final trade in trades)
                      DataRow(
                        cells: [
                          DataCell(Text(_formatDate(trade.date))),
                          DataCell(Text(trade.asset)),
                          DataCell(Text(trade.type)),
                          DataCell(Text(trade.volume.toString())),
                          DataCell(
                            Text(
                              _resultLabel(trade.realizedPnl),
                              style: TextStyle(
                                color: _resultColor(trade.realizedPnl),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              _formatSignedUsd(trade.realizedPnl),
                              style: TextStyle(
                                color: _resultColor(trade.realizedPnl),
                              ),
                            ),
                          ),
                        ],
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
