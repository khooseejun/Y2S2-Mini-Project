namespace RestaurantSystem.Models
{
    /// <summary>
    /// Display helpers for <see cref="PaymentStatus"/>.
    ///
    /// These live beside the status constants rather than inside PaymentStatus
    /// because the admin views compare against the plain string literals ("PAID").
    /// A Label/Tone pair here would clash with that comparison, and keeping the
    /// payment words in one place is what stops the Payments table drifting back
    /// into its own set of coloured pills.
    /// </summary>
    public static class PaymentStatusView
    {
        public static string Label(string? status) => status switch
        {
            PaymentStatus.Paid => "Paid",
            PaymentStatus.Unpaid => "Unpaid",
            PaymentStatus.Refunded => "Refunded",
            _ => status ?? "Unknown",
        };

        /// <summary>See <see cref="OrderStatus.Tone"/> — the same four tones.</summary>
        public static string Tone(string? status) => status switch
        {
            PaymentStatus.Paid => "ffg-status--good",
            PaymentStatus.Unpaid => "ffg-status--act",   // money is owed: needs the next action
            PaymentStatus.Refunded => "ffg-status--idle",
            _ => "ffg-status--idle",
        };
    }
}
