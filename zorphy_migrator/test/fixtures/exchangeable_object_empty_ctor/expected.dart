@ZorphyValue()
abstract class $ActivityButton {
  const $ActivityButton({
    required this.templateImage,
    required this.extensionIdentifier,
  });

  ///The image template for the activity button.
  final String templateImage;

  ///The extension identifier for the activity button.
  final String extensionIdentifier;
}
