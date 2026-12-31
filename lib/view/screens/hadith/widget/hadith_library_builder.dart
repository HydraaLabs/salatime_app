import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/data/hadith_library.dart';

/// Loads the hadiths in the app's language, then builds the screen's body.
class HadithLibraryBuilder extends StatefulWidget {
  const HadithLibraryBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, HadithLibrary library) builder;

  @override
  State<HadithLibraryBuilder> createState() => _HadithLibraryBuilderState();
}

class _HadithLibraryBuilderState extends State<HadithLibraryBuilder> {
  final _language = HadithLibrary.languageFor(Get.locale?.languageCode);
  late HadithLibrary? _library = HadithLibrary.ready(_language);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (_library == null) _load();
  }

  Future<void> _load() async {
    try {
      final library = await HadithLibrary.load(_language);
      if (mounted) setState(() => _library = library);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'hadith library',
        ),
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = _library;
    if (library != null) return widget.builder(context, library);
    return Center(
      child: _failed
          ? TextButton(
              onPressed: () {
                setState(() => _failed = false);
                _load();
              },
              child: Text('please_try_again'.tr),
            )
          : const CircularProgressIndicator(),
    );
  }
}
