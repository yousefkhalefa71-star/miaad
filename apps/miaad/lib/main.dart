import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config.dart';
import 'data/providers.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';
import 'widgets/startup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  BookingRepository? repository;
  if (AppConfig.hasSupabase) {
    await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabasePublishableKey);
    repository = SupabaseBookingRepository(Supabase.instance.client);
  }

  runApp(
    ProviderScope(
      overrides: [if (repository != null) repositoryProvider.overrideWithValue(repository)],
      child: repository == null ? const MiaadApp() : Startup(restore: repository.restore, child: const MiaadApp()),
    ),
  );
}
