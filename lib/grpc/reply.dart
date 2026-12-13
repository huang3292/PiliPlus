import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_marks.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:fixnum/fixnum.dart';

abstract final class ReplyGrpc {
  /// 当前视频简介，供「屏蔽复制简介评论」预设比对。
  ///
  /// 评论卡片是 stateless widget，拿不到 controller，所以走这个静态字段；
  /// 切换视频时会覆盖，缺数据时规则按放行处理。
  static String? videoIntro;

  // static Future replyInfo({required int rpid}) {
  //   return _request(
  //     GrpcUrl.replyInfo,
  //     ReplyInfoReq(rpid: Int64(rpid)),
  //     ReplyInfoReply.fromBuffer,
  //     onSuccess: (response) => response.reply,
  //   );
  // }

  static bool _hasGoods(Url url) =>
      url.hasExtra() &&
      (url.extra.goodsCmControl == Int64.ONE ||
          url.extra.hasGoodsItemId() ||
          url.extra.hasGoodsPrefetchedCache());

  /// 带货评论：正文里带带货链接，或者 `urls` 里带结构化的商品信息
  /// （后者正文可能一个字都没有，纯文本规则接不住）。
  ///
  /// ref BiliRoamingX
  @pragma('vm:prefer-inline')
  static bool _isGoodsReply(ReplyInfo reply) {
    return (reply.content.urls.isNotEmpty &&
            reply.content.urls.values.any(_hasGoods)) ||
        reply.content.message.contains(Constants.goodsUrlPrefix);
  }

  /// [intro] 是当前视频的简介，供「屏蔽复制简介评论」预设比对；
  /// 拿不到就传 null，规则会按缺数据放行。
  static FilterDecision decisionFor(ReplyInfo reply, {String? intro}) {
    // 卡片调用点拿不到 controller，回退到视频详情写入的静态简介。
    intro ??= videoIntro;
    final member = reply.member;
    final mid = reply.mid.toInt();
    final message = reply.content.message;
    return FilterJudge.decide(
      target: FilterTarget.reply,
      subject: FilterSubject(
        uid: mid > 0 ? mid : null,
        nickname: member.name,
        replyId: reply.id.toInt(),
        replyContent: message,
        level: member.hasLevel() ? member.level.toInt() : null,
        officialType: member.hasOfficialVerifyType()
            ? member.officialVerifyType.toInt()
            : null,
        vipType: member.hasVipType() ? member.vipType.toInt() : null,
        vipStatus: member.hasVipStatus() ? member.vipStatus.toInt() : null,
        videoIntro: intro,
        replyIsGoods: _isGoodsReply(reply),
      ),
    );
  }

  /// 命中隐藏时不删条目：结论按 rpid 记进 [FilterMarks]，评论 item 自己渲染
  /// 成折叠条。返回 true 表示这条真的不进列表——用户把动作设成了「完全隐藏」
  /// （内置预设「带货评论 / @ 刷屏 / 复制简介」的动作就是它）。
  static bool hideOrRemove(
    ReplyInfo reply, {
    bool forceMark = false,
    String? intro,
  }) {
    final decision = decisionFor(reply, intro: intro);
    if (!decision.isHidden) return false;
    if (decision.shouldRemove) {
      // 根评论不能从会话里拿掉，否则整串楼都打不开；也不适合插折叠条，
      // 就保持原样（和升级前的行为一致）。
      return !forceMark;
    }
    FilterMarks.put(FilterTarget.reply, reply.id.toString(), decision);
    return false;
  }

  static Future<LoadingState<MainListReply>> mainList({
    required int type,
    required int oid,
    Int64? rpid,
    required Mode mode,
    required String? offset,
    int emptyPageSkips = 0,
    Set<String>? seenOffsets,
    // Int64? cursorNext,
    String? intro,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.mainList,
      MainListReq(
        oid: Int64(oid),
        type: Int64(type),
        rpid: rpid,
        // cursor: CursorReq(
        //   mode: mode,
        //   next: cursorNext,
        // ),
        mode: mode,
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      MainListReply.fromBuffer,
    );
    if (res case Success(:final response)) {
      // keyword filter
      if (response.hasUpTop()) {
        final topReply = response.upTop;
        if (hideOrRemove(topReply, intro: intro)) {
          response.clearUpTop();
        } else {
          topReply.replies.removeWhere((i) => hideOrRemove(i, intro: intro));
        }
      }

      if (response.replies.isNotEmpty) {
        response.replies.removeWhere((item) {
          final dropped = hideOrRemove(item, intro: intro);
          if (item.replies.isNotEmpty) {
            item.replies.removeWhere((i) => hideOrRemove(i, intro: intro));
          }
          return dropped;
        });
      }

      if (response.replies.isEmpty && !response.hasUpTop()) {
        final nextOffset = response.paginationReply.nextOffset;
        final seen = seenOffsets ?? <String>{};
        if (nextOffset.isNotEmpty &&
            !response.cursor.isEnd &&
            emptyPageSkips < 20 &&
            seen.add(nextOffset)) {
          return mainList(
            type: type,
            oid: oid,
            rpid: rpid,
            mode: mode,
            offset: nextOffset,
            emptyPageSkips: emptyPageSkips + 1,
            seenOffsets: seen,
            intro: intro,
          );
        }
      }
    }
    return res;
  }

  static Future<LoadingState<DetailListReply>> detailList({
    required int type,
    required int oid,
    required int root,
    required int rpid,
    required Mode mode,
    required String? offset,
    Map<Int64, ReplyInfo>? removed,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.detailList,
      DetailListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        rpid: Int64(rpid),
        scene: DetailListScene.REPLY,
        mode: mode,
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DetailListReply.fromBuffer,
    );
    if (res case Success(:final data)) {
      hideOrRemove(data.root, forceMark: true);
      data.root.replies.removeWhere(
        removed == null
            ? hideOrRemove
            : (i) {
                final flag = hideOrRemove(i);
                if (flag) removed[i.id] = i;
                return flag;
              },
      );
    }
    return res;
  }

  static Future<LoadingState<FoldListResp>> foldList({
    required int type,
    required int oid,
    required FeedPagination pagination,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.foldList,
      FoldListReq(
        oid: Int64(oid),
        type: Int64(type),
        pagination: pagination,
      ),
      FoldListResp.fromBuffer,
    );
    return res..dataOrNull?.replies.removeWhere(hideOrRemove);
  }

  static Future<LoadingState<DialogListReply>> dialogList({
    required int type,
    required int oid,
    required int root,
    required int dialog,
    required String? offset,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.dialogList,
      DialogListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        dialog: Int64(dialog),
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DialogListReply.fromBuffer,
    );
    return res..dataOrNull?.replies.removeWhere(hideOrRemove);
  }

  static Future<LoadingState<SearchItemReply>> searchItem({
    required int page,
    required SearchItemType itemType,
    required int oid,
    required int type,
    String? keyword,
  }) {
    return GrpcReq.request(
      GrpcUrl.searchItem,
      SearchItemReq(
        cursor: SearchItemCursorReq(
          next: Int64(page),
          itemType: itemType,
        ),
        oid: Int64(oid),
        type: Int64(type),
        keyword: keyword,
      ),
      SearchItemReply.fromBuffer,
    );
  }

  static Future<LoadingState<TranslateReplyResp>> translateReply({
    required Int64 type,
    required Int64 oid,
    required Int64 rpid,
  }) {
    return GrpcReq.request(
      GrpcUrl.translateReply,
      TranslateReplyReq(
        type: type,
        oid: oid,
        rpids: [rpid],
      ),
      TranslateReplyResp.fromBuffer,
    );
  }
}
