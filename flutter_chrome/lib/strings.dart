import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/l10n.dart';

class RefugeStrings extends UiLocalizations {
  RefugeStrings({this.english = false});
  final bool english;
  @override
  String get back => english ? 'Back' : '返回';
  @override
  String get cancel => english ? 'Cancel' : '取消';
  @override
  String get clearSearch => english ? 'Clear search' : '清空搜索';
  @override
  String get close => english ? 'Close' : '关闭';
  @override
  String get copy => english ? 'Copy' : '复制';
  @override
  String get cut => english ? 'Cut' : '剪切';
  @override
  String get dialog => english ? 'Dialog' : '对话框';
  @override
  String get hidePassword => english ? 'Hide password' : '隐藏密码';
  @override
  String get more => english ? 'More' : '更多';
  @override
  String get noSearchResults => english ? 'No search results' : '没有搜索结果';
  @override
  String get paste => english ? 'Paste' : '粘贴';
  @override
  String get reset => english ? 'Reset' : '重置';
  @override
  String get select => english ? 'Select' : '选择';
  @override
  String get search => english ? 'Search' : '搜索';
  @override
  String get selectAll => english ? 'Select all' : '全选';
  @override
  String get showLess => english ? 'Collapse' : '收起';
  @override
  String get showMore => english ? 'Expand' : '展开';
  @override
  String get showPassword => english ? 'Show password' : '显示密码';
  @override
  String get sort => english ? 'Sort' : '排序';
  @override
  String get submit => english ? 'Submit' : '提交';
}

class RefugeStringsDelegate extends LocalizationsDelegate<UiLocalizations> {
  const RefugeStringsDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<UiLocalizations> load(Locale locale) =>
      SynchronousFuture(RefugeStrings(english: locale.languageCode == 'en'));
  @override
  bool shouldReload(RefugeStringsDelegate old) => false;
}
