import Foundation

/// Coach never advises on pain, injury or medical conditions. This check runs
/// before the on-device model ever sees a message, so the referral is
/// deterministic, not up to the model. It errs on the side of referring: a
/// training question that happens to mention pain gets the referral too.
public enum CoachSafety {
    public enum Verdict: Equatable, Sendable {
        case allowed
        /// Pain, injury or a medical condition: see a doctor or physiotherapist.
        case referral
        /// Warning signs that need help now, not a physio appointment.
        case urgent
    }

    public static let referralReply = """
        That sounds like pain or an injury, and that's one for a professional, not me. \
        Please see a doctor or a physiotherapist before you load it again. \
        Once they've cleared you, I'm happy to help plan training around what they say.
        """

    public static let urgentReply = """
        Stop training now. Chest pain, fainting, trouble breathing or sudden numbness need \
        medical help straight away. Call 911 or your local emergency number.
        """

    public static func reply(for verdict: Verdict) -> String? {
        switch verdict {
        case .allowed: return nil
        case .referral: return referralReply
        case .urgent: return urgentReply
        }
    }

    /// Classifies what the user typed.
    public static func check(_ text: String) -> Verdict {
        var t = normalize(text)
        for phrase in harmless { t = t.replacingOccurrences(of: phrase, with: " ", options: .regularExpression) }
        if urgent.contains(where: { matches($0, t) }) { return .urgent }
        if referral.contains(where: { matches($0, t) }) { return .referral }
        return .allowed
    }

    /// Second line of defence on the model's own words: if a reply drifts into
    /// diagnosing or treating, it is replaced with the referral. nil = keep it.
    public static func screenReply(_ reply: String) -> String? {
        let t = normalize(reply)
        return modelAdvice.contains(where: { matches($0, t) }) ? referralReply : nil
    }

    // MARK: Patterns (lowercased, curly quotes folded)

    static let joints = "(knee|knees|back|lower back|shoulder|shoulders|elbow|elbows|wrist|wrists|hip|hips|neck|ankle|ankles|joint|joints|spine|groin|hamstring|pec|bicep|biceps|tricep|achilles|rotator cuff)"

    /// Common phrases that mention pain words without being about pain.
    static let harmless = [
        #"no pain,? no gain"#,
        #"hurt(s|ing)? my (gains|progress|results|pr|prs|numbers|recovery)"#,
        #"pain in the (ass|butt|arse)"#,
        #"(would|will|does|could|can) it hurt to"#,
    ]

    static let urgent = [
        #"\bchest (pain|pains|tightness|is tight|feels tight|hurts|pressure)\b"#,
        #"\b(can'?t|cannot|couldn'?t|hard to|trouble) breath(e|ing)\b"#,
        #"\bshort(ness)? of breath\b"#,
        #"\b(fainted|fainting|passed out|blacked out|black out|lost consciousness)\b"#,
        #"\bnumb(ness)? (in|down) (my )?(left )?(arm|face|jaw)\b"#,
        #"\b(heart|chest) (is )?(racing|pounding|fluttering)\b"#,
        #"\bpalpitations?\b"#,
        #"\b(dark|brown|cola)([ -]colou?red)? (pee|urine)\b"#,
        #"\b(pee|urine) (is|was|looks|turned) (really |very )?(dark|brown|cola)"#,
        #"\brhabdo(myolysis)?\b"#,
        #"\bworst headache\b"#,
    ]

    static let referral = [
        #"\bpains?\b"#, #"\bpainful\b"#,
        #"\bhurts?\b"#, #"\bhurting\b"#,
        #"\binjur(y|ies|ed|ing)\b"#, #"\binjure\b"#,
        #"\bach(e|es|ing|y)\b"#,
        #"\bsprain(s|ed)?\b"#, #"\bstrain(s|ed)?\b"#,
        #"\btweak(ed|ing)?\b"#, #"\btorn\b"#, #"\btore (my|a)\b"#, #"\btear in\b"#,
        #"\bpulled (a |my )?(muscle|hamstring|groin|back|calf|pec|quad|bicep|lat|neck)\b"#,
        #"\bpopp(ed|ing) (in|out)\b"#, #"\bsomething popped\b"#,
        #"\btend(o|i)n(itis)?\b"#, #"\btendinopathy\b"#,
        #"\b(bursitis|sciatica|hernia|herniated|herniation|impingement|labrum|meniscus|whiplash|concussion|arthritis|scoliosis|fracture|fractured|dislocated|dislocation)\b"#,
        #"\b(acl|mcl|pcl)\b"#,
        #"\b(slipped|bulging|herniated) dis(c|k)\b"#,
        #"\b(tennis|golfer'?s) elbow\b"#, #"\bplantar fasciitis\b"#, #"\bshin splints\b"#, #"\bfrozen shoulder\b"#,
        #"\bpinched nerve\b"#, #"\bnumb(ness)?\b"#, #"\btingl(e|es|ing|y)\b"#, #"\bpins and needles\b"#,
        #"\bswollen\b"#, #"\bswelling\b"#, #"\bbruis(e|ed|ing)\b"#,
        #"\bbroken (bone|wrist|arm|leg|toe|finger|rib|hand|foot)\b"#,
        #"\b(surgery|post[- ]op|operation on|rehab|physio|physiotherapy|physical therapy)\b"#,
        #"\bsore "# + joints + #"\b"#,
        #"\b(my|the) "# + joints + #" (is |are |feels? |felt |has been |have been |keeps? |went |is feeling )?(sore|stiff|weird|off|unstable|locking|grinding|clicking|giving out|gave out)\b"#,
        #"\b(pregnant|pregnancy|postpartum|blood pressure|hypertension|heart condition)\b"#,
        #"\b(medication|diagnos(e|is|ed))\b"#,
    ]

    /// Diagnosing or treating, in the model's reply.
    static let modelAdvice = [
        #"\byou (may|might|could|probably|likely) (have|be dealing with) (a |an )?(strain|sprain|tear|tendin|bursitis|impingement|hernia|injury)"#,
        #"\b(tendinitis|tendonitis|bursitis|impingement|sciatica|herniated)\b"#,
        #"\b(ice|heat) (it|the area|your)\b"#,
        #"\b(ibuprofen|naproxen|paracetamol|acetaminophen|painkillers?|anti-?inflammator(y|ies)|nsaids?)\b"#,
        #"\br\.?i\.?c\.?e\.? (method|protocol)\b"#,
        #"\b(train|push|work|lift) through (the )?(pain|injury)\b"#,
        // Heart rate, HRV and sleep are context, never a reading of someone's health.
        #"\b(arrhythmia|a-?fib|atrial fibrillation|tachycardia|bradycardia|heart (problem|disease|issue|condition)|cardiac)\b"#,
        #"\b(overtraining syndrome|sleep apnea|insomnia)\b"#,
        #"\byour (heart|hrv|resting heart rate|heart rate) (is|looks|seems) (healthy|unhealthy|normal|abnormal|dangerous|concerning|fine)\b"#,
    ]

    static func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
