import 'package:PiliPlus/models/model_avatar.dart';
import 'package:PiliPlus/utils/parse_int.dart';

class Card {
  String? mid;
  String? name;
  String? face;
  BaseOfficialVerify? official;
  Vip? vip;

  /// 用户等级 Lv0~Lv6，名片接口在 `level_info.current_level` 里给。
  int? level;

  Card({
    this.mid,
    this.name,
    this.face,
    this.official,
    this.vip,
    this.level,
  });

  factory Card.fromJson(Map<String, dynamic> json) => Card(
    mid: json['mid'] as String?,
    name: json['name'] as String?,
    face: json['face'] as String?,
    official: json['Official'] == null
        ? null
        : BaseOfficialVerify.fromJson(
            json['Official'] as Map<String, dynamic>,
          ),
    vip: json['vip'] == null
        ? null
        : Vip.fromJson(json['vip'] as Map<String, dynamic>),
    level: json['level_info'] is Map
        ? safeToInt((json['level_info'] as Map)['current_level'])
        : null,
  );
}
