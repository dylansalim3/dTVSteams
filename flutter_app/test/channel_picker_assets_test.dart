import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/ui/channel_switcher.dart';

void main() {
  testWidgets('every channel is reachable in the picker with its bundled icon', (tester) async {
    ShowChannel? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) {
      return TextButton(
        onPressed: () => showUnifiedChannelPicker(
          context: context,
          activeId: ShowChannels.defaultChannel.id,
          onSelectShow: (channel) => selected = channel,
          onSelectDuboku: () {},
          onSelectKubb: () {},
        ),
        child: const Text('Open channels'),
      );
    }))));
    await tester.tap(find.text('Open channels'));
    await tester.pumpAndSettle();

    expect(ShowChannels.all.length, 16);
    for (final channel in ShowChannels.all) {
      expect(channel.iconAsset, 'assets/media/shows/${channel.id}.jpg');
      expect((await rootBundle.load(channel.iconAsset)).lengthInBytes, greaterThan(0));
      final row = find.byKey(ValueKey('channel_picker_item_${channel.id}'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      expect(find.descendant(of: row, matching: find.image(AssetImage(channel.iconAsset))), findsOneWidget);
    }
    await tester.tap(find.byKey(ValueKey('channel_picker_item_${ShowChannels.all.last.id}')));
    await tester.pumpAndSettle();
    expect(selected?.id, ShowChannels.all.last.id);
  });
}
