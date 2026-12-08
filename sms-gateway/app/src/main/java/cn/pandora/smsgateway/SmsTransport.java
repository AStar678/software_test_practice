package cn.pandora.smsgateway;

/**
 * Sending a text message is the only thing this app does. Keeping it behind an interface means a
 * modem, a vendor SDK or a cloud SMS provider can replace SmsManager without touching the queue,
 * the service loop or the backend contract.
 */
public interface SmsTransport {

    Result send(String phone, String content);

    final class Result {
        public final boolean ok;
        public final int code;
        public final String detail;

        private Result(boolean ok, int code, String detail) {
            this.ok = ok;
            this.code = code;
            this.detail = detail;
        }

        public static Result ok(int code, String detail) {
            return new Result(true, code, detail);
        }

        public static Result fail(int code, String detail) {
            return new Result(false, code, detail);
        }
    }
}
