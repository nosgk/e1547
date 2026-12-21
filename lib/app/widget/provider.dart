/// This file contains global, app-wide default providers.
///
/// They are not meant for usage further down the tree.
/// Using them in such a manner could cause conflicts,
/// because no two controllers should be attached to global singletons.
library;

import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_sub/flutter_sub.dart';

class IdentityClientProvider
    extends
        SubChangeNotifierProvider3<
          AppStorage,
          Settings,
          ClientFactory,
          IdentityClient
        > {
  IdentityClientProvider({super.child, TransitionBuilder? builder})
    : super(
        create: (context, storage, settings, factory) => IdentityClient(
          database: storage.sqlite,
          onCreate: factory.createDefaultIdentity,
        ),
        builder: (context, child) => Consumer2<IdentityClient, Settings>(
          builder: (context, client, settings, child) => SubListener(
            listenable: client,
            listener: () => settings.identity.value = client.identity.id,
            builder: (context) => SubValue<Future<void>>(
              create: () => client.activate(settings.identity.value),
              keys: [client],
              builder: (context, future) => LoadingLayer(
                future: future,
                builder: (context, _) =>
                    builder?.call(context, child) ?? child!,
                errorToString: (error) => 'Failed to activate identity: $error',
              ),
            ),
          ),
          child: child,
        ),
      );
}

class TraitsClientProvider
    extends
        SubChangeNotifierProvider3<
          AppStorage,
          IdentityClient,
          ClientFactory,
          TraitsClient
        > {
  TraitsClientProvider({super.child, TransitionBuilder? builder})
    : super(
        create: (context, storage, identities, factory) => TraitsClient(
          database: storage.sqlite,
          onCreate: (id) async {
            Identity? identity = await identities.getOrNull(id);
            if (identity == null) return null;
            return factory.createDefaultTraits(identity);
          },
        ),
        builder: (context, child) => Consumer2<TraitsClient, IdentityClient>(
          builder: (context, traits, identities, child) =>
              SubValue<Future<void>>(
                create: () => traits.activate(identities.identity.id),
                keys: [traits, identities, identities.identity],
                builder: (context, future) => LoadingLayer(
                  future: future,
                  builder: (context, _) =>
                      builder?.call(context, child) ?? child!,
                  errorToString: (error) => 'Failed to activate traits: $error',
                ),
              ),
          child: child,
        ),
      );
}

class SettingsProvider extends SubProvider<AppStorage, Settings> {
  SettingsProvider({super.child, TransitionBuilder? builder})
    : super(
        create: (context, databases) => Settings(databases.preferences),
        builder: (context, child) => PrivateTextFields(
          child: HandednessScope(
            child: DismissScope(
              enabled: context.watch<Settings>().swipeToClose,
              child: builder?.call(context, child) ?? child!,
            ),
          ),
        ),
      );
}

class BiometricsWatcherProvider
    extends SubChangeNotifierProvider0<BiometricsWatcher> {
  BiometricsWatcherProvider({super.child, super.builder})
    : super(create: (context) => BiometricsWatcher());
}

class ClientFactoryProvider extends SubProvider0<ClientFactory> {
  ClientFactoryProvider({super.child, super.builder})
    : super(create: (context) => ClientFactory());
}

class ClientProvider
    extends
        SubProvider5<
          AppStorage,
          IdentityClient,
          TraitsClient,
          ClientFactory,
          ProxyConfig?,
          Client
        > {
  ClientProvider({super.child, super.builder})
    : super(
        create: (context, storage, identities, traits, factory, proxy) =>
            factory.create(
              ClientConfig(
                identity: identities.identity,
                traits: traits.notifier,
                storage: storage,
              ),
              proxy: proxy,
            ),
        keys: (context) => [
          context.watch<IdentityClient>().identity,
          context.watch<TraitsClient>(), // notifier is created per identity
          context.watch<AppStorage>().queryCache,
          context.watch<ProxyConfig?>(),
        ],
        dispose: (context, client) => client.dispose(),
      );
}

class FileCacheProvider
    extends SubProvider2<AppStorage, ProxyConfig?, BaseCacheManager> {
  FileCacheProvider({super.child, super.builder})
    : super(
        create: (context, storage, proxy) =>
            createFileCache(database: storage.sqlite, proxy: proxy),
        dispose: (context, manager) => manager.dispose(),
      );
}

/// Provides the size-based [MediaCacheManager] for the file cache. Must
/// sit below [FileCacheProvider] and [SettingsProvider].
class MediaCacheProvider
    extends
        SubChangeNotifierProvider2<
          BaseCacheManager,
          AppStorage,
          MediaCacheManager
        > {
  MediaCacheProvider({super.child, super.builder})
    : super(
        create: (context, manager, storage) {
          final mediaCache = MediaCacheManager(
            manager: manager,
            repository: FileCacheRepository(database: storage.sqlite),
            limitMb: context.read<Settings>().mediaCacheLimitMb,
          );
          mediaCache.start();
          unawaited(mediaCache.refresh());
          return mediaCache;
        },
      );
}

class AppInfoClientProvider extends SubProvider<ProxyConfig?, AppInfoClient?> {
  AppInfoClientProvider({super.child, super.builder})
    : super(
        create: (context, proxy) => AppInfoClient(
          queryCache: context.read<AppStorage>().queryCache,
          proxy: proxy,
        ),
        dispose: (context, client) => client?.dispose(),
      );
}
