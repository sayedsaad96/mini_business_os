enum UserRole {
  owner,
  manager,
  cashier,
  accountant,
  viewer;

  String get arabicName {
    switch (this) {
      case UserRole.owner:
        return 'مالك المنشأة';
      case UserRole.manager:
        return 'مدير الفرع';
      case UserRole.cashier:
        return 'كاشير / مبيعات';
      case UserRole.accountant:
        return 'محاسب';
      case UserRole.viewer:
        return 'مشاهد / مستثمر';
    }
  }

  String get englishName {
    switch (this) {
      case UserRole.owner:
        return 'Owner';
      case UserRole.manager:
        return 'Branch Manager';
      case UserRole.cashier:
        return 'Cashier / Sales';
      case UserRole.accountant:
        return 'Accountant';
      case UserRole.viewer:
        return 'Viewer / Investor';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  int get hierarchyLevel {
    switch (this) {
      case UserRole.owner:
        return 100;
      case UserRole.manager:
        return 50;
      case UserRole.accountant:
        return 30;
      case UserRole.cashier:
        return 10;
      case UserRole.viewer:
        return 0;
    }
  }

  bool hasAuthorityOver(UserRole other) {
    return hierarchyLevel > other.hierarchyLevel;
  }

  bool hasEqualOrGreaterAuthorityThan(UserRole other) {
    return hierarchyLevel >= other.hierarchyLevel;
  }

  static UserRole fromString(String val) {
    switch (val.toLowerCase().trim()) {
      case 'owner':
        return UserRole.owner;
      case 'manager':
        return UserRole.manager;
      case 'accountant':
        return UserRole.accountant;
      case 'viewer':
        return UserRole.viewer;
      case 'cashier':
      default:
        return UserRole.cashier;
    }
  }
}
