import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const OTPVerificationApp());
}

class OTPVerificationApp extends StatelessWidget {
  const OTPVerificationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Secure OTP Verification',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      darkTheme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: Brightness.dark),
      ),
      themeMode: ThemeMode.system,
      home: const OTPVerificationScreen(),
    );
  }
}

class OTPVerificationScreen extends StatefulWidget {
  const OTPVerificationScreen({super.key});

  @override
  State<OTPVerificationScreen> createState() => _OTPVerificationScreenState();
}

class _OTPVerificationScreenState extends State<OTPVerificationScreen>
    with TickerProviderStateMixin {
  // === Controllers & Focus ===
  final List<TextEditingController> _controllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

  // === Animations ===
  late List<AnimationController> _scaleControllers;
  late List<Animation<double>> _scaleAnimations;
  late AnimationController _waveController;
  late Animation<double> _waveAnimation;

  // === Confetti ===
  late ConfettiController _confettiController;

  // === State ===
  String _generatedOTP = '';
  String _encryptedOTP = '';
  int _countdown = 30;
  Timer? _timer;
  Timer? _clipboardTimer;
  Timer? _debounceTimer;
  bool _isResendEnabled = false;
  bool _isLoading = false;
  bool _showSuccess = false;
  bool _showError = false;
  String? _clipboardOTP;

  // === Platform Channel ===
  static const MethodChannel _channel = MethodChannel('com.example.otp/auto_fill');

  // === Debug Mode ===
  bool get _isDebugMode => !bool.fromEnvironment('dart.vm.product');

  @override
  void initState() {
    super.initState();
    _confettiController = ConfettiController(duration: const Duration(seconds: 3));
    _setupAnimations();
    _generateNewOTP();
    _startCountdownTimer();
    _simulateEmailAutoFill();
    _listenForSMSAutoFill();
    _startClipboardMonitoring();

    // Safe clipboard check after first build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkClipboard();
    });
  }

  void _setupAnimations() {
    _scaleControllers = List.generate(
      6,
      (_) => AnimationController(vsync: this, duration: const Duration(milliseconds: 300)),
    );
    _scaleAnimations = _scaleControllers
        .map((c) => CurvedAnimation(parent: c, curve: Curves.elasticOut))
        .toList();

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _waveAnimation = CurvedAnimation(parent: _waveController, curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clipboardTimer?.cancel();
    _debounceTimer?.cancel();
    _confettiController.dispose();
    _waveController.dispose();
    for (var c in _controllers) c.dispose();
    for (var n in _focusNodes) n.dispose();
    for (var a in _scaleControllers) a.dispose();
    super.dispose();
  }

  // === OTP Management ===
  String _generateOTP() {
    final random = Random.secure();
    return List.generate(6, (_) => random.nextInt(10)).join();
  }

  String _encryptOTP(String otp) => base64Url.encode(utf8.encode(otp));
  String _decryptOTP(String encrypted) {
    try {
      return utf8.decode(base64Url.decode(encrypted));
    } catch (_) {
      return '';
    }
  }

  void _generateNewOTP() {
    _generatedOTP = _generateIfEmpty();
    _encryptedOTP = _encryptOTP(_generatedOTP);
    _showSuccess = false;
    _showError = false;
    _clearFields();
    if (_isDebugMode) debugPrint('Generated OTP: $_generatedOTP');
    _waveController.forward(from: 0.0);
    if (mounted) setState(() {});
  }

  String _generateIfEmpty() {
    if (_generatedOTP.isEmpty) return _generateOTP();
    return _generateOTP();
  }

  void _clearFields() {
    for (var c in _controllers) c.clear();
    for (var a in _scaleControllers) a.reverse();
  }

  // === Timer ===
  void _startCountdownTimer() {
    _countdown = 30;
    _isResendEnabled = false;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_countdown > 0) {
          _countdown--;
        } else {
          _isResendEnabled = true;
          _timer?.cancel();
        }
      });
    });
  }

  // === Input Handling ===
  void _onOTPChanged(String value, int index) {
    if (value.length == 1 && RegExp(r'\d').hasMatch(value)) {
      _scaleControllers[index].forward();
      if (index < 5) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    } else if (value.isEmpty) {
      _scaleControllers[index].reverse();
    }
    _validateOTP();
  }

  void _onKeyEvent(KeyEvent event, int index) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controllers[index].text.isEmpty && index > 0) {
        _focusNodes[index - 1].requestFocus();
        _controllers[index - 1].clear();
        _scaleControllers[index - 1].reverse();
      }
    }
  }

  String _getEnteredOTP() => _controllers.map((c) => c.text).join();

  void _validateOTP() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final entered = _getEnteredOTP();
      if (entered.length != 6) {
        setState(() {
          _showSuccess = false;
          _showError = false;
        });
        return;
      }

      final decrypted = _decryptOTP(_encryptedOTP);
      final isValid = entered == decrypted;

      setState(() {
        _showSuccess = isValid;
        _showError = !isValid;
      });

      if (isValid) {
        HapticFeedback.selectionClick();
        Future.delayed(const Duration(milliseconds: 400), () {
          if (mounted) {
            _confettiController.play();
            HapticFeedback.heavyImpact();
          }
        });
      } else {
        HapticFeedback.vibrate();
      }
    });
  }

  // === Auto-Fill ===
  Future<void> _simulateAutoFill(String code) async {
    if (_isLoading || !mounted) return;
    setState(() => _isLoading = true);
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    setState(() => _isLoading = false);

    for (int i = 0; i < 6; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      _controllers[i].text = code[i];
      _scaleControllers[i].forward();
    }
    _validateOTP();
  }

  void _simulateEmailAutoFill() {
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) _simulateAutoFill(_generatedOTP);
    });
  }

  Future<void> _listenForSMSAutoFill() async {
    try {
      final otp = await _channel.invokeMethod('getOTP');
      if (otp is String && otp.length == 6 && mounted) {
        _simulateAutoFill(otp);
      }
    } on PlatformException catch (e) {
      debugPrint('WebOTP Error: ${e.message}');
    }
  }

  // === Clipboard ===
  void _startClipboardMonitoring() {
    _clipboardTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _checkClipboard();
    });
  }

  Future<void> _checkClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && RegExp(r'^\d{6}$').hasMatch(text) && text != _clipboardOTP && mounted) {
      setState(() => _clipboardOTP = text);
      HapticFeedback.lightImpact();
    }
  }

  void _pasteFromClipboard() {
    if (_clipboardOTP != null) {
      _simulateAutoFill(_clipboardOTP!);
      setState(() => _clipboardOTP = null);
    }
  }

  // === Resend ===
  void _resendOTP() {
    if (!_isResendEnabled) return;
    _generateNewOTP();
    _startCountdownTimer();
    HapticFeedback.mediumImpact();
  }

  // === UI ===
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.grey[900] : const Color(0xFFF4F4F4),
      body: Stack(
        children: [
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeInOut,
                constraints: const BoxConstraints(maxWidth: 440),
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.3 : 0.1),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Text(
                      'Verify Your Identity',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Tooltip(
                      message: 'The code will auto-fill from SMS or email if permissions are granted.',
                      child: Text(
                        'Enter the 6-digit code sent to your phone or email.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey[600]),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // OTP Fields with Wave Animation
                    AnimatedBuilder(
                      animation: _waveAnimation,
                      builder: (context, child) {
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(6, (i) {
                            final delay = i * 0.1;
                            final progress = (_waveAnimation.value - delay).clamp(0.0, 1.0);
                            return Opacity(
                              opacity: progress > 0 ? 1.0 : 0.0,
                              child: Transform.translate(
                                offset: Offset(0, (1 - progress) * 30),
                                child: AnimatedBuilder(
                                  animation: _scaleAnimations[i],
                                  builder: (context, child) {
                                    return Transform.scale(
                                      scale: 0.85 + (_scaleAnimations[i].value * 0.15),
                                      child: SizedBox(
                                        width: 56,
                                        height: 56,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 4),
                                          child: Focus(
                                            onKeyEvent: (node, event) => _onKeyEvent(event, i) ? KeyEventResult.handled : KeyEventResult.ignored,
                                            child: TextFormField(
                                              controller: _controllers[i],
                                              focusNode: _focusNodes[i],
                                              obscureText: true,
                                              keyboardType: TextInputType.number,
                                              inputFormatters: [
                                                FilteringTextInputFormatter.digitsOnly,
                                                LengthLimitingTextInputFormatter(1),
                                              ],
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                                              decoration: InputDecoration(
                                                counterText: '',
                                                border: OutlineInputBorder(
                                                  borderRadius: BorderRadius.circular(14),
                                                  borderSide: BorderSide(color: Colors.grey[300]!),
                                                ),
                                                focusedBorder: OutlineInputBorder(
                                                  borderRadius: BorderRadius.circular(14),
                                                  borderSide: BorderSide(color: theme.colorScheme.primary, width: 2.5),
                                                ),
                                                filled: true,
                                                fillColor: isDark ? Colors.grey[800] : Colors.grey[50],
                                              ),
                                              onChanged: (v) => _onOTPChanged(v, i),
                                              textInputAction: i == 5 ? TextInputAction.done : TextInputAction.next,
                                              semanticsLabel: 'OTP digit ${i + 1}',
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          }),
                        );
                      },
                    ),

                    const SizedBox(height: 24),

                    // Loader
                    if (_isLoading)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          valueColor: AlwaysStoppedAnimation(theme.colorScheme.primary),
                        ),
                      )
                    else
                      const SizedBox(height: 36),

                    // Timer
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 300),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: _countdown <= 10
                            ? Colors.red
                            : _countdown <= 20
                                ? Colors.orange
                                : Colors.grey[600],
                      ),
                      child: Text('Expires in: $_countdown seconds'),
                    ),
                    const SizedBox(height: 16),

                    // Paste Button
                    if (_clipboardOTP != null)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        child: ElevatedButton.icon(
                          onPressed: _pasteFromClipboard,
                          icon: const Icon(Icons.content_paste_go, size: 18),
                          label: const Text('Paste from Clipboard'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),

                    const SizedBox(height: 12),

                    // Resend
                    TextButton(
                      onPressed: _isResendEnabled ? _resendOTP : null,
                      child: Text(
                        'Resend Code',
                        style: TextStyle(
                          fontSize: 15,
                          color: _isResendEnabled ? theme.colorScheme.primary : Colors.grey,
                          decoration: _isResendEnabled ? TextDecoration.underline : null,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Messages
                    AnimatedCrossFade(
                      firstChild: const Text(
                        'OTP Verified Successfully!',
                        style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      secondChild: const Text(
                        'Invalid OTP. Please try again.',
                        style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      crossFadeState: _showSuccess
                          ? CrossFadeState.showFirst
                          : _showError
                              ? CrossFadeState.showSecond
                              : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 300),
                      firstCurve: Curves.easeIn,
                      secondCurve: Curves.easeOut,
                    ),

                    // Debug OTP
                    if (_isDebugMode)
                      Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: _generatedOTP));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('OTP copied to clipboard!')),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.purple.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.purple.withOpacity(0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.key, size: 16, color: Colors.purple),
                                const SizedBox(width: 6),
                                SelectableText(
                                  'OTP: $_generatedOTP',
                                  style: const TextStyle(fontFamily: 'monospace', color: Colors.purple, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.copy, size: 14, color: Colors.purple),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Confetti
          Align(
            alignment: Alignment.topCenter,
            child: ConfettiWidget(
              confettiController: _confettiController,
              blastDirection: -pi / 2,
              emissionFrequency: 0.03,
              numberOfParticles: 50,
              gravity: 0.15,
              colors: const [Colors.green, Colors.blue, Colors.orange, Colors.purple, Colors.pink],
              shouldLoop: false,
            ),
          ),
        ],
      ),
    );
  }
}
static const MethodChannel _channel = MethodChannel('com.example.otp/auto_fill');

Future<void> startSmsRetriever() async {
  try {
    final String? otp = await _channel.invokeMethod('startSmsRetriever');
    if (otp != null) {
      // Auto-fill
    }
  } on PlatformException catch (e) {
    debugPrint("Failed: '${e.message}'.");
  }
}