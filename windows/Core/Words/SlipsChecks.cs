// The checks for Slips: what the log hears of an error that was caught.
namespace Blinkline;

public static class SlipsChecks {
    public static void Run(Action<string, bool> check) {
        var was = Slips.Say; var l = new List<string>(); Slips.Say = l.Add; try {
            for (int i = 0; i < 120; i++) Slips.Note(new IOException(@"C:\Users\mina\secret.txt"), "Finds", @"C:\Users\mina\src\Tools.cs"); Slips.Note(new AggregateException(new InvalidOperationException("Mina's letter")), "Finds", "/home/mina/Hands.cs");
            check("slips: once, then ten and a hundred times", l.Count == 4 && l[1].EndsWith(", 10 times") && l[2].EndsWith(", 100 times")); Slips.Note(new System.ComponentModel.Win32Exception(5), "Send", "Native.cs"); check("slips: the number that Windows gave", l[^1].EndsWith(" 00000005 in Native.Send")); check("slips: kind and place", l[0].StartsWith("slipped: IOException ") && l[0].EndsWith(" in Tools.Finds") && l[3].Contains("InvalidOperationException") && l[3].EndsWith(" in Hands.Finds")); check("slips: never what it said", !l.Any(x => x.Contains("mina", StringComparison.OrdinalIgnoreCase) || x.Contains("secret")));
        } finally { Slips.Say = was; }
    }
}
