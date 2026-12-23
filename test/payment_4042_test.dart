import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/features/workspace/installments_screen.dart';
import 'package:raha_life/features/finance/domain/finance_models.dart';
import 'package:shamsi_date/shamsi_date.dart';

void main() {
  test('late payment uses settlement date across month boundary and survives reload', () {
    final bill = FinanceTransaction(id:'a', accountId:'x', amountMinor: 210,
      type: FinanceTransactionType.bill, dateTime: DateTime(2026,1,30), seriesId:'s');
    final paid = bill.copyWith(paid: true, paymentTime: DateTime(2026,2,7));
    final saved = FinanceTransaction.fromJson(paid.toJson());
    expect(saved.seriesId, 's');
    expect(saved.postedAt, DateTime(2026,2,7));
    final state = FinanceState(accounts: const [FinanceAccount(id:'x', name:'Cash')], transactions:[saved]);
    expect(state.balancesByAccount(asOf: DateTime(2026,2))['x'], BigInt.zero);
    expect(state.balancesByAccount(asOf: DateTime(2026,3))['x'], BigInt.from(-210));
    expect(saved.copyWith(paid: false).paidAt, isNull);
  });
  test('monthly due dates clamp without drifting in either calendar', () {
    final start = Jalali(1405,6,31).toDateTime();
    expect(Jalali.fromDateTime(installmentDue(start,1,solar:true)).day, 30);
    expect(Jalali.fromDateTime(installmentDue(start,7,solar:true)).day, 31);
    expect(installmentDue(DateTime(2028,1,31),1,solar:false), DateTime(2028,2,29,9));
  });
}
