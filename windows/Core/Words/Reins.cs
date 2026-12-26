// Reins: is what goes on in the background still wanted? The pointer glides, a text is typed and a slow page is waited for, and all of that takes a while.
// Escape has to end it in the middle, and not only before the next step. Hands asks here before every click, every letter and every round of waiting.
namespace Blinkline;

public static class Reins {
    [ThreadStatic] static Func<bool>? go;
    /// Does something as long as wanted says yes. It counts for this thread alone, so what comes next is never held back by what was called off. Inside another one, both have to say yes.
    public static T Held<T>(Func<bool> wanted, Func<T> f) { var was = go; go = was == null ? wanted : () => was() && wanted(); try { return f(); } finally { go = was; } }
    /// It was called off. Nothing more is clicked, typed or waited for.
    public static bool Off => go?.Invoke() == false;
}
