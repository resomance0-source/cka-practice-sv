FROM nginx:1.28-alpine
COPY default.conf /etc/nginx/conf.d/default.conf
USER nginx
# Skip the stock entrypoint scripts: the image runs with a read-only root filesystem.
ENTRYPOINT ["/usr/sbin/nginx"]
CMD ["-g", "daemon off;"]
