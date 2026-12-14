"""Makes the certificates for t_tls in the directory argv[1], with the openssl command.

ca.pem          a CA (EC P-256)
server.pem/key  signed by ca, for DNS:localhost, IP:127.0.0.1, IP:::1 (EC P-256)
rsa.pem/key     the same names, an RSA 2048 key (the ECDHE_RSA suites)
noip.pem/key    signed by ca, for DNS:localhost only: an IP address must not match it
other-ca.pem    a second CA that signed nothing here: trusting it alone must fail
client.pem/key  signed by ca, CN=kubeclient-admin, extendedKeyUsage clientAuth (EC P-256)
client-rsa.pem/key  the same, an RSA 2048 key
client-ed25519.pem/key  the same, an Ed25519 key (kubeclient must refuse it: BearSSL has no Ed25519)
client-other.pem/key  signed by other-ca: a server that trusts ca alone must refuse it
expired.pem/key signed by ca, for the same names, valid from 2020-01-01 to 2020-01-02
bundle.pem      other-ca.pem and ca.pem, with a private key between them (skipped by the reader)

Nothing is printed on success; openssl's errors go to stderr and the exit code is not 0.
"""
import os
import subprocess
import sys

d = sys.argv[1]
os.makedirs(d, exist_ok=True)


def p(name):
    return os.path.join(d, name)


def run(*args):
    subprocess.run(["openssl", *args], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)


def ca(name):
    run("req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes",
        "-keyout", p(name + ".key"), "-out", p(name + ".pem"), "-days", "3650",
        "-subj", "/CN=kubeclient test " + name,
        "-addext", "basicConstraints=critical,CA:TRUE",
        "-addext", "keyUsage=critical,keyCertSign,cRLSign")


def leaf(name, san, key=("-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256"), dates=None,
         eku="serverAuth", signer="ca", cn=None):
    run("req", "-new", *key, "-nodes", "-keyout", p(name + ".key"), "-out", p(name + ".csr"),
        "-subj", "/CN=" + (cn or name))
    ext = p(name + ".ext")
    with open(ext, "w") as f:
        f.write(("subjectAltName=" + san + "\n" if san else "") +
                "basicConstraints=critical,CA:FALSE\n"
                "keyUsage=critical,digitalSignature,keyEncipherment\n"
                "extendedKeyUsage=" + eku + "\n")
    if dates is None:
        run("x509", "-req", "-in", p(name + ".csr"), "-CA", p(signer + ".pem"), "-CAkey", p(signer + ".key"),
            "-CAcreateserial", "-out", p(name + ".pem"), "-days", "3650", "-extfile", ext)
    else:
        # `openssl x509` cannot set dates in the past; `openssl ca` can
        cadir = p("cadb")
        os.makedirs(cadir, exist_ok=True)
        open(os.path.join(cadir, "index.txt"), "w").close()
        with open(os.path.join(cadir, "serial"), "w") as f:
            f.write("1000\n")
        conf = p("ca.cnf")
        with open(conf, "w") as f:
            f.write("[ca]\ndefault_ca=t\n[t]\ndir=%s\ndatabase=$dir/index.txt\nserial=$dir/serial\n"
                    "new_certs_dir=$dir\ndefault_md=sha256\npolicy=pol\ncopy_extensions=none\n"
                    "[pol]\ncommonName=supplied\n" % cadir)
        run("ca", "-batch", "-config", conf, "-in", p(name + ".csr"), "-cert", p("ca.pem"),
            "-keyfile", p("ca.key"), "-out", p(name + ".pem"), "-extfile", ext, "-notext",
            "-startdate", dates[0], "-enddate", dates[1])


ca("ca")
ca("other-ca")
names = "DNS:localhost,IP:127.0.0.1,IP:::1"
leaf("server", names)
leaf("rsa", names, key=("-newkey", "rsa:2048"))
leaf("noip", "DNS:localhost")
leaf("client", "", cn="kubeclient-admin", eku="clientAuth")
leaf("client-rsa", "", key=("-newkey", "rsa:2048"), cn="kubeclient-admin", eku="clientAuth")
leaf("client-ed25519", "", key=("-newkey", "ed25519"), cn="kubeclient-admin", eku="clientAuth")
leaf("client-other", "", cn="kubeclient-admin", eku="clientAuth", signer="other-ca")
leaf("expired", names, dates=("20200101000000Z", "20200102000000Z"))
with open(p("bundle.pem"), "w") as f:
    for part in ["other-ca.pem", "other-ca.key", "ca.pem"]:
        with open(p(part)) as g:
            f.write(g.read())
