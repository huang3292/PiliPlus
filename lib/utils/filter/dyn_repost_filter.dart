import 'package:PiliPlus/grpc/bilibili/app/dynamic/v2.pb.dart'
    show
        Description,
        DynamicItem,
        ModuleAuthor,
        ModuleDesc,
        ModuleOpusSummary,
        Paragraph,
        TextNode;
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';

abstract final class DynRepostFilter {
  static FilterSubject subjectFor(DynamicItem item) {
    ModuleAuthor? author;
    ModuleDesc? desc;
    ModuleOpusSummary? summary = item.extend.hasOpusSummary()
        ? item.extend.opusSummary
        : null;
    for (final module in item.modules) {
      switch (module.moduleType) {
        case .module_author:
          author = module.moduleAuthor;
        case .module_desc:
          desc = module.moduleDesc;
        case .module_opus_summary:
          summary ??= module.moduleOpusSummary;
        default:
      }
    }

    final user = author?.hasAuthor() == true ? author!.author : null;
    return FilterSubject(
      uid: user?.hasMid() == true
          ? user!.mid.toInt()
          : author?.hasMid() == true
          ? author!.mid.toInt()
          : null,
      nickname: user?.hasName() == true ? user!.name : null,
      dynId: int.tryParse(item.extend.dynIdStr),
      dynText: _body(summary, desc, item.extend.desc),
      dynTitle: _title(summary),
      dynOrigText: _descriptions(item.extend.origDesc),
      level: user?.hasLevel() == true ? user!.level : null,
      officialType: user?.hasOfficial() == true
          ? user!.official.type
          : null,
      vipType: user?.hasVip() == true ? user!.vip.type : null,
      vipStatus: user?.hasVip() == true ? user!.vip.status : null,
    );
  }

  /// 转发列表的接口只给原文作者的昵称（`orig_name`），拿不到 UID，所以原文
  /// 作者只能按昵称匹配；EXAMPLE：按 UID 的规则只作用于转发者本人。
  static FilterSubject? origSubjectFor(DynamicItem item) {
    final name = item.extend.hasOrigName() ? item.extend.origName : '';
    if (name.isEmpty) return null;
    return FilterSubject(
      nickname: name,
      dynOrigText: _descriptions(item.extend.origDesc),
    );
  }

  static FilterDecision decide(DynamicItem item) {
    final orig = origSubjectFor(item);
    return FilterJudge.decideAny(
      target: FilterTarget.dyn,
      subjects: [subjectFor(item), if (orig != null) orig],
      dynamicContext: DynamicContext.repost,
    );
  }

  /// 动态标题：专栏/视频卡片标题。
  static String? _title(ModuleOpusSummary? summary) {
    if (summary == null || !summary.hasTitle()) return null;
    final text = _paragraphText(summary.title);
    return text.isEmpty ? null : text;
  }

  /// 动态正文：摘要 + 描述（不含标题）。
  static String? _body(
    ModuleOpusSummary? summary,
    ModuleDesc? desc,
    Iterable<Description> extendDesc,
  ) {
    final text = [
      if (summary?.hasSummary() == true) _paragraphText(summary!.summary),
      if (desc?.hasText() == true) desc!.text,
      if (desc != null && desc.desc.isNotEmpty) _descriptions(desc.desc),
      if (extendDesc.isNotEmpty) _descriptions(extendDesc),
    ].join();
    return text.isEmpty ? null : text;
  }

  static String _paragraphText(Paragraph paragraph) =>
      paragraph.hasText() ? _nodesText(paragraph.text.nodes) : '';

  static String _nodesText(Iterable<TextNode> nodes) =>
      nodes.map((node) => node.rawText).join();

  static String _descriptions(Iterable<Description> descriptions) => descriptions
      .map((description) => description.text.isNotEmpty
          ? description.text
          : description.origText)
      .join();
}
