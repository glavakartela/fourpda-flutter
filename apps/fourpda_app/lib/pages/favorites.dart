import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../local_store.dart';
import 'topic.dart';

/// Избранное: темы, отмеченные звёздочкой на этом устройстве, а также быстрые
/// переходы к избранному и упоминаниям на сайте.
class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key, required this.client});
  final FourpdaClient client;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: LocalFavorites.instance,
      builder: (context, _) {
        final items = LocalFavorites.instance.items;
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.star_outline),
                    label: const Text('Избранное на сайте'),
                    onPressed: () => openExternal(context, favoritesUrl),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.alternate_email),
                    label: const Text('Упоминания на сайте'),
                    onPressed: () => openExternal(context, mentionsUrl),
                  ),
                ],
              ),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    'Пока пусто: откройте тему и нажмите ☆ в заголовке, чтобы сохранить её здесь.',
                    textAlign: TextAlign.center,
                    style: t.textTheme.bodyMedium?.copyWith(
                      color: t.colorScheme.outline,
                    ),
                  ),
                ),
              ),
            for (final f in items)
              ListTile(
                leading: const Icon(Icons.star),
                title: Text(
                  f.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Убрать',
                  icon: const Icon(Icons.close),
                  onPressed:
                      () => LocalFavorites.instance.toggle(f.id, f.title),
                ),
                onTap:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder:
                            (_) => TopicPage(
                              client: client,
                              id: f.id,
                              title: f.title,
                            ),
                      ),
                    ),
              ),
          ],
        );
      },
    );
  }
}
