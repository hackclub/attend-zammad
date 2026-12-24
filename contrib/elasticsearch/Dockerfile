# The stock image runs as uid 1000 and cannot write to a volume owned by root, which is what hosts
# without fsGroup (such as Orchard) mount. This one fixes the owner first, then drops root.
FROM docker.elastic.co/elasticsearch/elasticsearch:8.17.4

USER root
COPY --chmod=0755 entrypoint.sh /usr/local/bin/volume-entrypoint.sh

ENTRYPOINT ["/bin/tini", "--", "/usr/local/bin/volume-entrypoint.sh"]
CMD ["eswrapper"]
