// Calm: two looks at a window, compared by what matters. What changes by itself all the time says nothing about whether a step worked.
namespace Blinkline;

public static class Calm {
    /// Without clocks and counters, and without the address that a browser shows at the bottom while the pointer rests on a link.
    public static string Of(string s) => Rx.Swap(Rx.Swap(s, @"(?m)^- (https?|file)://\S+$", ""), @"\[\d+\] |\b\d+(:\d\d)+\b|\b[\d.,]+ ?[KMB]? ?(views?|likes?|comments?|seconds?|secs?|minutes?|mins?|hours?|watching|online)\b|\b(just now|typing…?|typing\.\.\.)", "", true);
    /// Also without the place of the cursor, except in a text field. A click beside a link takes the cursor away from where it was, and nothing else happens.
    public static string Bare(string s) => Of(Rx.Swap(s, @"(?m)^(\[\d+\] (?!text )[^\n]*?) \(cursor here\)", "$1"));
}
