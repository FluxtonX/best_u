import 'package:cloud_functions/cloud_functions.dart';

class PromotionService {
  Future<bool> redeem(String code) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('redeemPromotion')
        .call({'code': code});
    final data = result.data;
    return data is Map && data['alreadyRedeemed'] == true;
  }
}
