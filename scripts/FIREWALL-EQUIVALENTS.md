# Firewall equivalents: nftables, iptables, firewalld

Chapter 9 teaches one policy and three ways to express it. This file is the
repository copy of that comparison. Pick one owner for the ruleset and stay
with it; firewalld and a hand-written nftables file will overwrite each other
on reload.

The policy in every example:

- default deny inbound and forward
- allow established and related traffic
- allow SSH only from the management network, 10.50.0.0/24
- allow the application zone (app0) to reach the database zone (data0) on 5432

## nftables

```nft
table inet filter {
    chain input {
        type filter hook input priority 0; policy drop;
        ct state established,related accept
        ip saddr 10.50.0.0/24 tcp dport 22 accept
    }
    chain forward {
        type filter hook forward priority 0; policy drop;
        ct state established,related accept
        iif app0 oif data0 tcp dport 5432 accept
    }
}
```

Load and persist:

```bash
sudo nft -c -f nftables-baseline.conf
sudo cp nftables-baseline.conf /etc/nftables.conf
sudo systemctl enable --now nftables
```

## iptables

```bash
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT -s 10.50.0.0/24 -p tcp --dport 22 -j ACCEPT
iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A FORWARD -i app0 -o data0 -p tcp --dport 5432 -j ACCEPT
```

On RHEL 9, iptables is a compatibility frontend over nftables. Persist with
`iptables-save` and the `iptables` service, not by editing both.

## firewalld

```bash
firewall-cmd --permanent --set-default-zone=drop
firewall-cmd --permanent --new-zone=mgmt
firewall-cmd --permanent --zone=mgmt --add-source=10.50.0.0/24
firewall-cmd --permanent --zone=mgmt --add-service=ssh
firewall-cmd --permanent --zone=internal --add-rich-rule='rule family=ipv4 source address=10.30.0.0/24 destination address=10.40.0.0/24 port port=5432 protocol=tcp accept'
firewall-cmd --reload
```

firewalld owns nftables while it runs. Use zones for host policy, and do not
load a second hand-written ruleset on the same host.

## What actually differs

| Question | nftables | iptables | firewalld |
|---|---|---|---|
| What it is | kernel ruleset | compatibility frontend | zone manager |
| Unit of policy | table and chain | rule appended in order | zone and rich rule |
| Apply model | one atomic transaction | rule by rule | reload zones |
| Persistence | `/etc/nftables.conf` | `iptables-save` | `--permanent` plus reload |
| Best fit | routers, edge, reproducible IaC | legacy or vendor requirement | zone-based hosts |

## Verify

```bash
sudo nft list ruleset
sudo iptables -S
sudo firewall-cmd --list-all-zones
```

All three read the same kernel ruleset. If `nft list ruleset` and the frontend
disagree, two owners are fighting.
