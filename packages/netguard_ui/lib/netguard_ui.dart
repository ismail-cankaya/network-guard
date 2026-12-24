/// Güvenlik ağının yönetim ekranları. Uygulama yalnız [GuardLink]'i sağlar ve [GuardView]'ı
/// kendi sayfasına koyar.
library;

export 'src/controller.dart';
export 'src/domain.dart' show normalizeSite, isWideSuffix;
export 'src/link.dart';
export 'src/model.dart';
export 'src/shared.dart' show GuardShare;
export 'src/view.dart' show GuardView;
