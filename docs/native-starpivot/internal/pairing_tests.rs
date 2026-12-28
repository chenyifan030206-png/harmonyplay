#[cfg(test)]
mod enrollment {
    use super::*;
    #[test]
    fn automatic_m1_has_only_method_and_state() {
        assert_eq!(PairSetupClient::initial_request(), [0, 1, 0, 6, 1, 1]);
    }
    #[test]
    fn invalid_or_rejected_replies_stop_enrollment() {
        for bytes in [&[6, 1, 4][..], &[6, 1, 2, 7, 1, 2]] {
            let reply = strict_tlv(bytes).unwrap();
            assert!(validate_pair_reply("pair-setup", &reply, 2).is_err());
        }
        assert!(strict_tlv(&[6, 1, 2, 6, 1, 2]).is_err());
        assert!(strict_tlv(&[6, 1]).is_err());
    }
    #[test]
    fn malformed_srp_inputs_fail() {
        assert!(Srp6aClient::start(&[0; 15], &[1; 384]).is_err());
        assert!(Srp6aClient::start(&[0; 16], &[1; 383]).is_err());
        assert!(Srp6aClient::start(&[0; 16], &[0; 384]).is_err());
    }
    #[test]
    fn missing_or_invalid_server_proof_fails() {
        let client = Srp6aClient::start(&[0; 16], &[1; 384]).unwrap();
        assert!(!client.server_proof_valid(&[]));
        assert!(!client.server_proof_valid(&[0; 64]));
    }
    #[test]
    fn signed_receiver_identity_is_mandatory() {
        let body = tlv8::encode(&[
            Item { t: tlv8::TYPE_IDENTIFIER, v: b"unit".to_vec() },
            Item { t: tlv8::TYPE_PUBLIC_KEY, v: vec![1; 32] },
            Item { t: tlv8::TYPE_SIGNATURE, v: vec![0; 64] },
        ]);
        assert!(PairSetupClient::verify_m6(&[1; 64], &body, &|_| {}).is_err());
    }
}
