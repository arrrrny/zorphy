@ZorphyValue()
abstract class $NavigationAction {
  const $NavigationAction({
    required this.request,
    required this.isForMainFrame,
    this.hasGesture,
    this.title = 'default-title',
  });

  ///The URL request object associated with the navigation action.
  final URLRequest request;

  ///Indicates whether the request was made for the main frame.
  final bool isForMainFrame;

  ///Gets whether a gesture was associated with the request.
  final bool? hasGesture;

  ///The title of the document being navigated to.
  final String? title;
}

@ZorphyValue()
abstract class $URLRequest {
  const $URLRequest({this.url});

  ///The URL of the request.
  final String? url;
}
