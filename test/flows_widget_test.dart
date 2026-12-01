import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:simples_qr/core/app_services.dart';
import 'package:simples_qr/data/local/catalog_cache.dart';
import 'package:simples_qr/domain/catalog.dart';
import 'package:simples_qr/features/auth/auth_view.dart';
import 'package:simples_qr/features/auth/auth_view_model.dart';
import 'package:simples_qr/features/catalog/favorites_view.dart';
import 'package:simples_qr/features/catalog/menu_view.dart';

void main() {
  late AppServices services;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    services = AppServices(
      cache: CatalogCache(
        await SharedPreferences.getInstance(),
        useSqlite: false,
      ),
      client: SupabaseClient('https://example.supabase.co', 'public-key'),
    );
  });
  tearDown(() async {
    await services.client!.dispose();
  });
  testWidgets('Cadastro impede envio de email e senha inválidos', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuthView(services: services, mode: AuthMode.register),
      ),
    );
    await tester.enterText(find.byType(TextFormField).at(0), 'invalido');
    await tester.enterText(find.byType(TextFormField).at(1), '123');
    await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
    await tester.pump();
    expect(find.text('Informe um e-mail válido.'), findsOneWidget);
    expect(find.text('Use pelo menos 8 caracteres.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Detalhes salvam favorito e confirmam remoção', (tester) async {
    const p = Product(
      id: 'p',
      restaurantId: 'r',
      categoryId: 'c',
      name: 'Café',
      priceCents: 1290,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ProductView(services: services, args: const ProductArgs(p)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Salvar nos favoritos'));
    await tester.tap(find.text('Salvar nos favoritos'));
    await tester.pumpAndSettle();
    expect((await services.cache.favorites()).single.id, 'p');
    await tester.tap(find.text('Remover dos favoritos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect((await services.cache.favorites()).length, 1);
    await tester.tap(find.text('Remover dos favoritos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(await services.cache.favorites(), isEmpty);
  });

  testWidgets('A busca do cardápio continua acessível durante a rolagem', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(340, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    const restaurant = Restaurant(
      id: 'r',
      ownerId: 'u',
      name: 'Bistrô da Praça',
      slug: 'bistro-da-praca',
      published: true,
    );
    final queries = <String?>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'public-key',
      httpClient: MockClient((request) async {
        final table = request.url.pathSegments.last;
        final search = request.url.queryParameters['name'];
        if (table == 'products') queries.add(search);
        final rows = switch (table) {
          'restaurants' => [restaurant.toMap()],
          'categories' => [
            {'id': 'c', 'restaurant_id': 'r', 'name': 'Cafés', 'position': 0},
          ],
          'products' when search == null => List.generate(
            12,
            (index) => Product(
              id: '$index',
              restaurantId: 'r',
              categoryId: 'c',
              name: 'Café $index',
              priceCents: 1200,
            ).toMap(),
          ),
          _ => [],
        };
        return http.Response(
          jsonEncode(rows),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MenuView(
          services: AppServices(cache: services.cache, client: client),
          slug: restaurant.slug,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(restaurant.name), findsOneWidget);
    expect(find.text('Cafés'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -430));
    await tester.pumpAndSettle();
    final search = find.byType(TextField).hitTestable();
    expect(search, findsOneWidget);
    await tester.enterText(search, 'mocha');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(queries.last, 'ilike.%mocha%');

    await tester.tap(find.byTooltip('Limpar busca'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(queries.last, isNull);
    expect(find.byTooltip('Limpar busca'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
