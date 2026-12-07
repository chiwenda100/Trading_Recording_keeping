import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'trading_page.dart';

void main() {
  runApp(const TradingManagementApp());
}

class TradingManagementApp extends StatefulWidget {
  const TradingManagementApp({super.key});

  @override
  State<TradingManagementApp> createState() => _TradingManagementAppState();
}

class _TradingManagementAppState extends State<TradingManagementApp> {
  ThemeMode _themeMode = ThemeMode.system;
  String? _appearanceError;

  @override
  void initState() {
    super.initState();
    _loadAppearance();
  }

  Future<void> _loadAppearance() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString('appearance_mode');
      final mode = ThemeMode.values.where((value) => value.name == saved);
      if (!mounted) return;
      setState(() {
        _themeMode = mode.isEmpty ? ThemeMode.system : mode.first;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _appearanceError = 'Unable to load saved appearance settings: $error';
      });
    }
  }

  Future<void> _saveAppearance(ThemeMode mode) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString('appearance_mode', mode.name);
      if (!saved) {
        throw StateError('The appearance preference was not saved.');
      }
      if (!mounted) return;
      setState(() {
        _themeMode = mode;
        _appearanceError = null;
      });
    } catch (error) {
      throw StateError('Unable to save the appearance setting: $error');
    }
  }

  ThemeData _theme(Brightness brightness) {
    const navy = Color(0xFF142B4A);
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: isDark ? const Color(0xFF9AB8FF) : navy,
      brightness: brightness,
      primary: isDark ? const Color(0xFF9AB8FF) : navy,
      surface: isDark ? const Color(0xFF172233) : Colors.white,
    );
    final border = isDark
        ? const Color(0xFF344256)
        : const Color(0xFFDCE3EC);
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor:
          isDark ? const Color(0xFF101722) : const Color(0xFFF3F6FA),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trading Management',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: _themeMode,
      home: AuthenticationPage(
        themeMode: _themeMode,
        appearanceError: _appearanceError,
        onThemeModeChanged: _saveAppearance,
      ),
    );
  }
}

class AuthenticationPage extends StatefulWidget {
  const AuthenticationPage({
    required this.themeMode,
    required this.onThemeModeChanged,
    this.appearanceError,
    super.key,
  });

  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode) onThemeModeChanged;
  final String? appearanceError;

  @override
  State<AuthenticationPage> createState() => _AuthenticationPageState();
}

class _AuthenticationPageState extends State<AuthenticationPage> {
  final _authService = AuthService();
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isRegistering = false;
  bool _isBusy = false;
  bool _isCheckingSession = true;
  String? _message;
  AuthUser? _user;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await _authService.currentUser();
      if (!mounted) return;
      setState(() {
        _user = user;
        _isCheckingSession = false;
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.message;
        _isCheckingSession = false;
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isBusy = true;
      _message = null;
    });

    try {
      final user = _isRegistering
          ? await _authService.register(
              name: _nameController.text.trim(),
              email: _emailController.text.trim(),
              password: _passwordController.text,
            )
          : await _authService.login(
              email: _emailController.text.trim(),
              password: _passwordController.text,
            );
      if (!mounted) return;
      setState(() {
        _user = user;
        _isBusy = false;
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.message;
        _isBusy = false;
      });
    }
  }

  Future<void> _signOut() async {
    setState(() {
      _isBusy = true;
      _message = null;
    });
    try {
      await _authService.logout();
      if (!mounted) return;
      setState(() {
        _user = null;
        _isBusy = false;
        _passwordController.clear();
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.message;
        _isBusy = false;
      });
    }
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Enter your email address.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Enter your password.';
    if (value.length < 8) return 'Use at least 8 characters.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _isCheckingSession
            ? const Center(child: CircularProgressIndicator())
            : _user == null
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: _buildForm(),
                      ),
                    ),
                  )
                : TradingPage(
                    user: _user!,
                    onSignOut: _signOut,
                    isSigningOut: _isBusy,
                    onUserUpdated: (user) => setState(() => _user = user),
                    themeMode: widget.themeMode,
                    appearanceError: widget.appearanceError,
                    onThemeModeChanged: widget.onThemeModeChanged,
                    signOutError: _message,
                  ),
      ),
    );
  }

  Widget _buildForm() {
    return Card(
      elevation: 2,
      shadowColor: const Color(0x1A142B4A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.account_balance,
                size: 42,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 18),
              Text(
                _isRegistering ? 'Create your account' : 'Welcome back',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                _isRegistering
                    ? 'Get started with Trading Management.'
                    : 'Sign in to continue to Trading Management.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 28),
              if (_isRegistering) ...[
                TextFormField(
                  key: const ValueKey('name-field'),
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Enter your name.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                key: const ValueKey('email-field'),
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: _validateEmail,
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const ValueKey('password-field'),
                controller: _passwordController,
                obscureText: true,
                textInputAction: TextInputAction.done,
                autofillHints: [
                  _isRegistering
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock_outline),
                ),
                validator: _validatePassword,
              ),
              if (_message != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _message!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              FilledButton(
                onPressed: _isBusy ? null : _submit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isBusy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(_isRegistering ? 'Create account' : 'Sign in'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _isBusy
                    ? null
                    : () => setState(() {
                          _isRegistering = !_isRegistering;
                          _message = null;
                        }),
                child: Text(
                  _isRegistering
                      ? 'Already have an account? Sign in'
                      : 'New here? Create an account',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}
