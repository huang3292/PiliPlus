part of 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';

void showReplyCopyDialog(
  BuildContext context,
  String message,
  Map<String, Emote> emotes,
) {
  bool showEmote = false;
  showDialog(
    context: context,
    builder: (context) => Dialog(
      constraints: const BoxConstraints.tightFor(width: 380),
      child: Padding(
        padding: const .symmetric(horizontal: 20, vertical: 16),
        child: SelectionArea(
          contextMenuBuilder: (_, state) {
            final buttonItems = state.contextMenuButtonItems;
            if (emotes.isNotEmpty) {
              buttonItems.insertOrAdd(
                3,
                ContextMenuButtonItem(
                  label: showEmote ? '文本' : '表情',
                  onPressed: () {
                    state.hideAndClear();
                    showEmote = !showEmote;
                    (context as Element).markNeedsBuild();
                  },
                ),
              );
            }
            state.addLaunchMenuIfNeeded(buttonItems, index: 4);
            if (state.isUncollapsed) {
              buttonItems.add(
                ContextMenuButtonItem(
                  onPressed: () {
                    final selected = state.selectedText!;
                    showConfirmDialog(
                      context: context,
                      title: const Text('加入本地隐藏？'),
                      content: Text('评论正文 包含「$selected」'),
                      onConfirm: () async {
                        final exists = FilterStore.config.rules.any(
                          (rule) =>
                              rule.enabled &&
                              rule.targets.contains(FilterTarget.reply) &&
                              rule.conditions.length == 1 &&
                              rule.conditions.single.field ==
                                  FilterField.replyContent &&
                              rule.conditions.single.op == FilterOp.contains &&
                              rule.conditions.single.values.single == selected,
                        );
                        if (exists) {
                          SmartDialog.showToast('这条规则已经存在');
                          return;
                        }
                        await FilterStore.upsert(
                          FilterRule(
                            id: FilterStore.nextId(),
                            targets: const {FilterTarget.reply},
                            conditions: [
                              FilterCondition(
                                field: FilterField.replyContent,
                                op: FilterOp.contains,
                                values: [selected],
                              ),
                            ],
                          ),
                        );
                        SmartDialog.showToast('已加入本地隐藏');
                      },
                    );
                  },
                  label: '加入本地隐藏',
                ),
              );
            }
            return AdaptiveTextSelectionToolbar.buttonItems(
              buttonItems: buttonItems,
              anchors: state.contextMenuAnchors,
            );
          },
          child: SingleChildScrollView(
            child: Text.rich(
              showEmote
                  ? TextSpan(
                      children: emotes.entries.mapIndexed(
                        (i, e) {
                          final emote = e.value;
                          final size = emote.size.toInt() * 25.0;
                          return TextSpan(
                            children: [
                              if (i != 0) const TextSpan(text: '\n\n'),
                              WidgetSpan(
                                child: NetworkImgLayer(
                                  src: emote.url,
                                  type: .emote,
                                  width: size,
                                  height: size,
                                ),
                              ),
                              TextSpan(text: '\n${e.key}\n${emote.url}'),
                            ],
                          );
                        },
                      ).toList(),
                    )
                  : TextSpan(text: message),
              style: const TextStyle(fontSize: 15, height: 1.7),
            ),
          ),
        ),
      ),
    ),
  );
}
