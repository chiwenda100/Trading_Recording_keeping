import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'analysis_service.dart';
import 'trading_service.dart';

class TradingAnalysisPage extends StatefulWidget {
  const TradingAnalysisPage({
    required this.accountId,
    required this.trades,
    super.key,
  });

  final int accountId;
  final List<TradeRecord> trades;

  @override
  State<TradingAnalysisPage> createState() => _TradingAnalysisPageState();
}

class _TradingAnalysisPageState extends State<TradingAnalysisPage> {
  final _service = AnalysisService();
  final _formKey = GlobalKey<FormState>();
  final _higherDescription = TextEditingController();
  final _middleDescription = TextEditingController();
  final _lowerDescription = TextEditingController();

  List<AnalysisRecord> _analyses = [];
  AnalysisImageFile? _higherImage;
  AnalysisImageFile? _middleImage;
  AnalysisImageFile? _lowerImage;
  int? _selectedTradeId;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAddingAnalysis = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedTradeId = widget.trades.isEmpty ? null : widget.trades.first.id;
    _loadAnalyses();
  }

  @override
  void dispose() {
    _higherDescription.dispose();
    _middleDescription.dispose();
    _lowerDescription.dispose();
    super.dispose();
  }

  Future<void> _loadAnalyses() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final analyses = await _service.loadAnalyses(widget.accountId);
      if (!mounted) return;
      setState(() {
        _analyses = analyses;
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

  Future<void> _pickImage(String timeframe) async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _error = 'Could not read the selected image.');
        return;
      }
      if (bytes.length > 5 * 1024 * 1024) {
        setState(() => _error = 'Each image must be 5 MB or smaller.');
        return;
      }
      final selectedImage = AnalysisImageFile(name: file.name, bytes: bytes);
      setState(() {
        _error = null;
        if (timeframe == 'higher') {
          _higherImage = selectedImage;
        } else if (timeframe == 'middle') {
          _middleImage = selectedImage;
        } else {
          _lowerImage = selectedImage;
        }
      });
    } on PlatformException {
      setState(() => _error = 'The image picker could not open this file.');
    }
  }

  Future<void> _saveAnalysis() async {
    if (!_formKey.currentState!.validate()) return;
    final higher = _higherImage;
    final middle = _middleImage;
    final lower = _lowerImage;
    final tradeId = _selectedTradeId;
    if (higher == null || middle == null || lower == null || tradeId == null) {
      setState(() {
        _error = 'Choose a trade and an image for all three timeframes.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final analysis = await _service.saveAnalysis(
        accountId: widget.accountId,
        tradeId: tradeId,
        higherImage: higher,
        higherDescription: _higherDescription.text.trim(),
        middleImage: middle,
        middleDescription: _middleDescription.text.trim(),
        lowerImage: lower,
        lowerDescription: _lowerDescription.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _analyses.insert(0, analysis);
        _isSaving = false;
        _isAddingAnalysis = false;
      });
      _resetForm();
    } on TradingException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isSaving = false;
      });
    }
  }

  void _resetForm() {
    _higherImage = null;
    _middleImage = null;
    _lowerImage = null;
    _higherDescription.clear();
    _middleDescription.clear();
    _lowerDescription.clear();
    _selectedTradeId = widget.trades.isEmpty ? null : widget.trades.first.id;
  }

  String? _validateDescription(String? value, String timeframe) {
    final description = value?.trim() ?? '';
    if (description.isEmpty) return 'Describe your $timeframe timeframe view.';
    if (description.length > 5000) return 'Use 5,000 characters or fewer.';
    return null;
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _formatResult(double pnl) {
    if (pnl < 0) return '-\$${pnl.abs().toStringAsFixed(2)}';
    if (pnl > 0) return '+\$${pnl.toStringAsFixed(2)}';
    return '\$0.00';
  }

  Color _resultColor(String result) {
    if (result == 'Loss') return const Color(0xFFB42318);
    if (result == 'Profit') return const Color(0xFF16845B);
    return Theme.of(context).colorScheme.onSurfaceVariant;
  }

  @override
  Widget build(BuildContext context) {
    return _isLoading
        ? const Center(child: CircularProgressIndicator())
        : Center(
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
                  if (widget.trades.isEmpty)
                    _buildNoTradesPrompt()
                  else ...[
                    if (_isAddingAnalysis)
                      _buildForm()
                    else
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: () => setState(() {
                            _error = null;
                            _isAddingAnalysis = true;
                          }),
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('New analysis'),
                        ),
                      ),
                    const SizedBox(height: 20),
                    _buildAnalysisHistory(),
                  ],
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
          'Trading Analysis',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          'Compare higher, middle, and lower timeframe setups against trade results.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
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

  Widget _buildNoTradesPrompt() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Record a trade first',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Trading Analysis links to an Asset Record so each analysis can '
              'show the trade’s actual profit, loss, or breakeven result.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'New timeframe analysis',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<int>(
                initialValue: _selectedTradeId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Link to Asset Record trade',
                  prefixIcon: Icon(Icons.link),
                ),
                items: widget.trades
                    .map(
                      (trade) => DropdownMenuItem(
                        value: trade.id,
                        child: Text(
                          '${_formatDate(trade.date)} · ${trade.asset} · '
                          '${trade.type} · ${_formatResult(trade.realizedPnl)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _isSaving
                    ? null
                    : (value) => setState(() => _selectedTradeId = value),
                validator: (value) =>
                    value == null ? 'Select an Asset Record trade.' : null,
              ),
              const SizedBox(height: 18),
              _buildTimeframeFields(
                title: 'Higher timeframe',
                timeframe: 'higher',
                controller: _higherDescription,
                image: _higherImage,
              ),
              const SizedBox(height: 14),
              _buildTimeframeFields(
                title: 'Middle timeframe',
                timeframe: 'middle',
                controller: _middleDescription,
                image: _middleImage,
              ),
              const SizedBox(height: 14),
              _buildTimeframeFields(
                title: 'Lower timeframe',
                timeframe: 'lower',
                controller: _lowerDescription,
                image: _lowerImage,
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _isSaving ? null : _saveAnalysis,
                    child: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save analysis'),
                  ),
                  OutlinedButton(
                    onPressed: _isSaving
                        ? null
                        : () {
                            _resetForm();
                            setState(() {
                              _error = null;
                              _isAddingAnalysis = false;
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

  Widget _buildTimeframeFields({
    required String title,
    required String timeframe,
    required TextEditingController controller,
    required AnalysisImageFile? image,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final imagePreview = image == null
              ? _emptyImagePreview()
              : Image.memory(image.bytes, fit: BoxFit.cover);
          final imageArea = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: double.infinity,
                  height: 190,
                  child: imagePreview,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isSaving ? null : () => _pickImage(timeframe),
                icon: const Icon(Icons.upload_file),
                label: Text(image == null ? 'Upload image' : 'Change image'),
              ),
              if (image != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    image.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              if (image == null)
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'JPEG, PNG, or WebP · up to 5 MB',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          );
          final descriptionField = TextFormField(
            controller: controller,
            minLines: 5,
            maxLines: 8,
            maxLength: 5000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: '$title description',
              hintText: 'Explain what this timeframe image shows...',
              alignLabelWithHint: true,
            ),
            validator: (value) => _validateDescription(value, title),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
              const SizedBox(height: 14),
              if (constraints.maxWidth >= 760)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: imageArea),
                    const SizedBox(width: 20),
                    Expanded(child: descriptionField),
                  ],
                )
              else ...[
                imageArea,
                const SizedBox(height: 16),
                descriptionField,
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _emptyImagePreview() {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.add_photo_alternate_outlined,
            size: 38,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          SizedBox(height: 8),
          Text(
            'No image selected',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalysisHistory() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Analysis history',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const SizedBox(height: 14),
            if (_analyses.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 24),
                child: Text(
                  'No analyses yet. Create one to compare all three timeframes.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (var index = 0; index < _analyses.length; index++) ...[
                if (index > 0)
                  const Divider(height: 24, indent: 20, endIndent: 20),
                _buildAnalysisCard(_analyses[index]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildAnalysisCard(AnalysisRecord analysis) {
    final resultColor = _resultColor(analysis.result);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${analysis.asset} · ${analysis.tradeType} · '
                '${_formatDate(analysis.tradeDate)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: resultColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${analysis.result} · ${_formatResult(analysis.realizedPnl)}',
                  style: TextStyle(
                    color: resultColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1050
                  ? 3
                  : constraints.maxWidth >= 700
                      ? 2
                      : 1;
              final gap = 14.0;
              final width =
                  (constraints.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(
                    width: width,
                    child: _savedTimeframeCard(
                      analysis: analysis,
                      timeframe: 'higher',
                      title: 'Higher timeframe',
                      description: analysis.higherDescription,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _savedTimeframeCard(
                      analysis: analysis,
                      timeframe: 'middle',
                      title: 'Middle timeframe',
                      description: analysis.middleDescription,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _savedTimeframeCard(
                      analysis: analysis,
                      timeframe: 'lower',
                      title: 'Lower timeframe',
                      description: analysis.lowerDescription,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _savedTimeframeCard({
    required AnalysisRecord analysis,
    required String timeframe,
    required String title,
    required String description,
  }) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Text(
              title,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            height: 190,
            child: _AnalysisImage(
              key: ValueKey('${analysis.id}-$timeframe'),
              service: _service,
              analysisId: analysis.id,
              timeframe: timeframe,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(description, style: const TextStyle(height: 1.45)),
          ),
        ],
      ),
    );
  }
}

class _AnalysisImage extends StatefulWidget {
  const _AnalysisImage({
    required this.service,
    required this.analysisId,
    required this.timeframe,
    super.key,
  });

  final AnalysisService service;
  final int analysisId;
  final String timeframe;

  @override
  State<_AnalysisImage> createState() => _AnalysisImageState();
}

class _AnalysisImageState extends State<_AnalysisImage> {
  late Future<Uint8List> _image;

  @override
  void initState() {
    super.initState();
    _image = widget.service.loadImage(widget.analysisId, widget.timeframe);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return Image.memory(
          snapshot.data!,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}
