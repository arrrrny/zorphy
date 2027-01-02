/// A customer record exchanged between systems.
/// Carries the customer identity and contact details.
@ExchangeableObject()
class Customer_ {
  /// The unique customer identifier.
  String id;

  /// The customer's email address.
  String? email;

  Customer_({required this.id, this.email});
}
