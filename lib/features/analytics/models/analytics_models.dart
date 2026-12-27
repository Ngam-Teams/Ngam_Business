import 'package:flutter/material.dart';

/// Selected reporting window for the Analytics dashboard and drilldown pages.
enum AnalyticsPeriod {
  today,
  sevenDays,
  thirtyDays,
  thisYear;

  String get labelKey {
    switch (this) {
      case AnalyticsPeriod.today:
        return 'analytics.period_today';
      case AnalyticsPeriod.sevenDays:
        return 'analytics.period_7_days';
      case AnalyticsPeriod.thirtyDays:
        return 'analytics.period_30_days';
      case AnalyticsPeriod.thisYear:
        return 'analytics.period_this_year';
    }
  }

  String get shortLabelKey {
    switch (this) {
      case AnalyticsPeriod.today:
        return 'analytics.period_short_today';
      case AnalyticsPeriod.sevenDays:
        return 'analytics.period_short_7d';
      case AnalyticsPeriod.thirtyDays:
        return 'analytics.period_short_30d';
      case AnalyticsPeriod.thisYear:
        return 'analytics.period_short_year';
    }
  }

  String get queryValue {
    switch (this) {
      case AnalyticsPeriod.today:
        return 'today';
      case AnalyticsPeriod.sevenDays:
        return '7d';
      case AnalyticsPeriod.thirtyDays:
        return '30d';
      case AnalyticsPeriod.thisYear:
        return 'year';
    }
  }

  static AnalyticsPeriod fromQuery(String? raw) {
    switch ((raw ?? '').toLowerCase().trim()) {
      case 'today':
        return AnalyticsPeriod.today;
      case '30d':
      case 'thirtydays':
        return AnalyticsPeriod.thirtyDays;
      case 'year':
      case 'thisyear':
        return AnalyticsPeriod.thisYear;
      case '7d':
      case 'sevendays':
      default:
        return AnalyticsPeriod.sevenDays;
    }
  }

  /// Exact inclusive-start / exclusive-end local range for the current window.
  DateTimeRange currentRange(DateTime now) {
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrowStart = todayStart.add(const Duration(days: 1));
    switch (this) {
      case AnalyticsPeriod.today:
        return DateTimeRange(start: todayStart, end: tomorrowStart);
      case AnalyticsPeriod.sevenDays:
        return DateTimeRange(
          start: todayStart.subtract(const Duration(days: 6)),
          end: tomorrowStart,
        );
      case AnalyticsPeriod.thirtyDays:
        return DateTimeRange(
          start: todayStart.subtract(const Duration(days: 29)),
          end: tomorrowStart,
        );
      case AnalyticsPeriod.thisYear:
        return DateTimeRange(
          start: DateTime(now.year, 1, 1),
          end: tomorrowStart,
        );
    }
  }

  /// Equivalent immediately preceding period used for honest growth delta calculation.
  DateTimeRange previousRange(DateTime now) {
    final cur = currentRange(now);
    switch (this) {
      case AnalyticsPeriod.today:
        return DateTimeRange(
          start: cur.start.subtract(const Duration(days: 1)),
          end: cur.start,
        );
      case AnalyticsPeriod.sevenDays:
        return DateTimeRange(
          start: cur.start.subtract(const Duration(days: 7)),
          end: cur.start,
        );
      case AnalyticsPeriod.thirtyDays:
        return DateTimeRange(
          start: cur.start.subtract(const Duration(days: 30)),
          end: cur.start,
        );
      case AnalyticsPeriod.thisYear:
        final prevStart = DateTime(now.year - 1, 1, 1);
        final elapsed = now.difference(cur.start);
        return DateTimeRange(
          start: prevStart,
          end: prevStart.add(elapsed),
        );
    }
  }
}

class RevenueBucket {
  final String label;
  final double ordersRevenue;
  final double bookingsRevenue;
  final int transactionCount;
  final bool isCurrent;

  const RevenueBucket({
    required this.label,
    required this.ordersRevenue,
    required this.bookingsRevenue,
    required this.transactionCount,
    this.isCurrent = false,
  });

  double get totalRevenue => ordersRevenue + bookingsRevenue;
}

class HourlyTrafficSlot {
  final int startHour;
  final String label;
  final int count;
  final double revenue;

  const HourlyTrafficSlot({
    required this.startHour,
    required this.label,
    required this.count,
    required this.revenue,
  });
}

class WeekdayTrafficSlot {
  final int weekday; // 1 = Mon .. 7 = Sun
  final int count;
  final double revenue;

  const WeekdayTrafficSlot({
    required this.weekday,
    required this.count,
    required this.revenue,
  });
}

class BreakdownItem {
  final String key;
  final String labelKey;
  final int count;
  final double amount;
  final double percentage; // 0..100
  final Color color;

  const BreakdownItem({
    required this.key,
    required this.labelKey,
    required this.count,
    required this.amount,
    required this.percentage,
    required this.color,
  });
}

class TopItemStat {
  final String name;
  final String? itemId;
  final int quantity;
  final double revenue;
  final double? estimatedCost;
  final bool isBookingService;

  const TopItemStat({
    required this.name,
    this.itemId,
    required this.quantity,
    required this.revenue,
    this.estimatedCost,
    this.isBookingService = false,
  });

  double? get estimatedProfit =>
      estimatedCost != null ? (revenue - estimatedCost!) : null;
}

class StockAlertItem {
  final String id;
  final String name;
  final int stock;
  final int threshold;
  final double price;
  final String unit;
  final String? imageUrl;

  const StockAlertItem({
    required this.id,
    required this.name,
    required this.stock,
    required this.threshold,
    required this.price,
    required this.unit,
    this.imageUrl,
  });

  bool get isOutOfStock => stock <= 0;
}

class TopCustomerStat {
  final String name;
  final String? phone;
  final int visits;
  final double totalSpent;

  const TopCustomerStat({
    required this.name,
    this.phone,
    required this.visits,
    required this.totalSpent,
  });
}

class AnalyticsTransactionItem {
  final String id;
  final String refCode;
  final bool isBooking;
  final String title;
  final String customerName;
  final String? customerPhone;
  final double grossAmount;
  final double netAmount;
  final double shippingFee;
  final double discountAmount;
  final String status;
  final String paymentMethod;
  final String channelKey;
  final DateTime createdAt;
  final bool isCancelledOrRefunded;

  const AnalyticsTransactionItem({
    required this.id,
    required this.refCode,
    required this.isBooking,
    required this.title,
    required this.customerName,
    this.customerPhone,
    required this.grossAmount,
    required this.netAmount,
    required this.shippingFee,
    required this.discountAmount,
    required this.status,
    required this.paymentMethod,
    required this.channelKey,
    required this.createdAt,
    required this.isCancelledOrRefunded,
  });
}

enum InsightSeverity { positive, info, warning, alert }

class AnalyticsSmartInsight {
  final String id;
  final InsightSeverity severity;
  final String titleKey;
  final List<String> titleArgs;
  final String descKey;
  final List<String> descArgs;
  final String actionRoute;
  final String actionLabelKey;

  const AnalyticsSmartInsight({
    required this.id,
    required this.severity,
    required this.titleKey,
    this.titleArgs = const [],
    required this.descKey,
    this.descArgs = const [],
    required this.actionRoute,
    required this.actionLabelKey,
  });
}

/// Complete real-time analytics snapshot for a chosen [AnalyticsPeriod].
class AnalyticsPeriodData {
  final AnalyticsPeriod period;
  final DateTime fetchedAt;
  final String businessName;

  // Revenue & Profit
  final double totalRevenue; // Orders net + Bookings net
  final double previousTotalRevenue;
  final double? revenueGrowthPercent;
  final double grossSales; // Before shipping & discounts
  final double ordersNetRevenue;
  final double bookingsRevenue;
  final double shippingFeesTotal;
  final double discountsTotal;
  final double cancelledRefundedValue;
  final int cancelledRefundedCount;
  final double estimatedCostOfGoods;
  final double estimatedGrossProfit;
  final double? estimatedMarginPercent;
  final int costTrackedSalesCount;

  // Cash vs Online settlement
  final double cashRevenue;
  final double onlineRevenue;

  // Volume & Operations
  final int totalTransactions;
  final int previousTotalTransactions;
  final double? transactionsGrowthPercent;
  final int validOrdersCount;
  final int validBookingsCount;
  final int pendingOrdersCount;
  final int pendingBookingsCount;
  final int completedOrdersCount;
  final int completedBookingsCount;
  final int cancelledOrdersCount;
  final int cancelledBookingsCount;
  final int noShowBookingsCount;
  final double cancellationRatePercent;
  final double avgOrderValue;
  final double previousAvgOrderValue;
  final double? aovGrowthPercent;

  // Forward-looking schedule health
  final int upcomingBookingsCount;
  final double upcomingBookingsValue;

  // Catalogue & Inventory
  final int activeCatalogueCount;
  final int outOfStockCount;
  final int lowStockCount;
  final double totalInventoryValue;
  final List<StockAlertItem> stockAlerts;

  // Customers & Retention
  final int uniqueCustomersCount;
  final int previousUniqueCustomersCount;
  final int newCustomersCount;
  final int returningCustomersCount;
  final double repeatRatePercent;
  final List<TopCustomerStat> topCustomers;

  // Reputation & Promotions
  final double averageRating;
  final int totalReviewsCount;
  final int unrepliedReviewsCount;
  final int activeVouchersCount;
  final int totalVoucherRedemptions;

  // Series & Breakdowns
  final List<RevenueBucket> revenueSeries;
  final List<double> revenueSparkline;
  final List<double> transactionsSparkline;
  final List<HourlyTrafficSlot> peakHours;
  final List<WeekdayTrafficSlot> weekdayTraffic;
  final String? peakHourLabel;
  final int peakHourCount;
  final int? busiestWeekday;
  final double busiestWeekdayRevenue;
  final List<BreakdownItem> salesChannels;
  final List<BreakdownItem> paymentMethods;
  final List<TopItemStat> topProducts;
  final List<TopItemStat> topServices;
  final List<AnalyticsTransactionItem> transactions;
  final List<AnalyticsSmartInsight> insights;

  const AnalyticsPeriodData({
    required this.period,
    required this.fetchedAt,
    required this.businessName,
    required this.totalRevenue,
    required this.previousTotalRevenue,
    this.revenueGrowthPercent,
    required this.grossSales,
    required this.ordersNetRevenue,
    required this.bookingsRevenue,
    required this.shippingFeesTotal,
    required this.discountsTotal,
    required this.cancelledRefundedValue,
    required this.cancelledRefundedCount,
    required this.estimatedCostOfGoods,
    required this.estimatedGrossProfit,
    this.estimatedMarginPercent,
    required this.costTrackedSalesCount,
    required this.cashRevenue,
    required this.onlineRevenue,
    required this.totalTransactions,
    required this.previousTotalTransactions,
    this.transactionsGrowthPercent,
    required this.validOrdersCount,
    required this.validBookingsCount,
    required this.pendingOrdersCount,
    required this.pendingBookingsCount,
    required this.completedOrdersCount,
    required this.completedBookingsCount,
    required this.cancelledOrdersCount,
    required this.cancelledBookingsCount,
    required this.noShowBookingsCount,
    required this.cancellationRatePercent,
    required this.avgOrderValue,
    required this.previousAvgOrderValue,
    this.aovGrowthPercent,
    required this.upcomingBookingsCount,
    required this.upcomingBookingsValue,
    required this.activeCatalogueCount,
    required this.outOfStockCount,
    required this.lowStockCount,
    required this.totalInventoryValue,
    required this.stockAlerts,
    required this.uniqueCustomersCount,
    required this.previousUniqueCustomersCount,
    required this.newCustomersCount,
    required this.returningCustomersCount,
    required this.repeatRatePercent,
    required this.topCustomers,
    required this.averageRating,
    required this.totalReviewsCount,
    required this.unrepliedReviewsCount,
    required this.activeVouchersCount,
    required this.totalVoucherRedemptions,
    required this.revenueSeries,
    required this.revenueSparkline,
    required this.transactionsSparkline,
    required this.peakHours,
    required this.weekdayTraffic,
    this.peakHourLabel,
    required this.peakHourCount,
    this.busiestWeekday,
    required this.busiestWeekdayRevenue,
    required this.salesChannels,
    required this.paymentMethods,
    required this.topProducts,
    required this.topServices,
    required this.transactions,
    required this.insights,
  });

  int get totalPendingCount => pendingOrdersCount + pendingBookingsCount;
  int get totalStockIssueCount => outOfStockCount + lowStockCount;

  static AnalyticsPeriodData empty(AnalyticsPeriod period, {String businessName = 'Ngam Business'}) {
    return AnalyticsPeriodData(
      period: period,
      fetchedAt: DateTime.now(),
      businessName: businessName,
      totalRevenue: 0.0,
      previousTotalRevenue: 0.0,
      revenueGrowthPercent: null,
      grossSales: 0.0,
      ordersNetRevenue: 0.0,
      bookingsRevenue: 0.0,
      shippingFeesTotal: 0.0,
      discountsTotal: 0.0,
      cancelledRefundedValue: 0.0,
      cancelledRefundedCount: 0,
      estimatedCostOfGoods: 0.0,
      estimatedGrossProfit: 0.0,
      estimatedMarginPercent: null,
      costTrackedSalesCount: 0,
      cashRevenue: 0.0,
      onlineRevenue: 0.0,
      totalTransactions: 0,
      previousTotalTransactions: 0,
      transactionsGrowthPercent: null,
      validOrdersCount: 0,
      validBookingsCount: 0,
      pendingOrdersCount: 0,
      pendingBookingsCount: 0,
      completedOrdersCount: 0,
      completedBookingsCount: 0,
      cancelledOrdersCount: 0,
      cancelledBookingsCount: 0,
      noShowBookingsCount: 0,
      cancellationRatePercent: 0.0,
      avgOrderValue: 0.0,
      previousAvgOrderValue: 0.0,
      aovGrowthPercent: null,
      upcomingBookingsCount: 0,
      upcomingBookingsValue: 0.0,
      activeCatalogueCount: 0,
      outOfStockCount: 0,
      lowStockCount: 0,
      totalInventoryValue: 0.0,
      stockAlerts: const [],
      uniqueCustomersCount: 0,
      previousUniqueCustomersCount: 0,
      newCustomersCount: 0,
      returningCustomersCount: 0,
      repeatRatePercent: 0.0,
      topCustomers: const [],
      averageRating: 0.0,
      totalReviewsCount: 0,
      unrepliedReviewsCount: 0,
      activeVouchersCount: 0,
      totalVoucherRedemptions: 0,
      revenueSeries: const [],
      revenueSparkline: const [0.0, 0.0, 0.0, 0.0],
      transactionsSparkline: const [0.0, 0.0, 0.0, 0.0],
      peakHours: const [],
      weekdayTraffic: const [],
      peakHourLabel: null,
      peakHourCount: 0,
      busiestWeekday: null,
      busiestWeekdayRevenue: 0.0,
      salesChannels: const [],
      paymentMethods: const [],
      topProducts: const [],
      topServices: const [],
      transactions: const [],
      insights: const [],
    );
  }
}
