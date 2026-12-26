FROM ghcr.io/matco/connectiq-tester:latest

COPY entrypoint.sh /root/entrypoint.sh
COPY tester.sh /connectiq/bin/tester.sh
RUN chmod +x /root/entrypoint.sh /connectiq/bin/tester.sh

ENTRYPOINT ["/root/entrypoint.sh"]
