import Foundation

/// მოკლე შეფასებები ხელსაწყოებისთვის. დასკვნას Diagnosis ადგენს.
public enum Advisor {
    public static func difficulty(_ n: Int) -> String { switch n { case 1: return "მარტივი"; case 2: return "საშუალო"; case 3: return "რთული"; case 4...: return "ძალიან რთული"; default: return "" } }

    /// ბატარეის და გენერატორის შეფასება ძაბვით
    public static func battery(_ v: Double, engineRunning: Bool) -> (String, Health) {
        if engineRunning {
            if v < 13.2 { return ("დამუხტვა სუსტია. შეამოწმე გენერატორი და ღვედი.", .fault) }
            if v > 15.0 { return ("დამუხტვის ძაბვა ძალიან მაღალია. შეამოწმე რეგულატორი.", .fault) }
            return ("გენერატორი ნორმალურად მუხტავს.", .ok)
        }
        if v < 11.8 { return ("ბატარეა დაცლილია.", .fault) }
        if v < 12.3 { return ("ბატარეა ნაწილობრივ დაცლილია.", .warning) }
        return ("ბატარეის ძაბვა ნორმაშია.", .ok)
    }
}
