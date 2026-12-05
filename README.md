# Kubernetes-REST

A Perl REST Client for the Kubernetes API

## Description

Kubernetes::REST provides a simple, object-oriented interface to the Kubernetes API using IO::K8s resource classes. The IO::K8s classes know their own metadata (API version, kind, whether they're namespaced), so URL building is automatic.

For async applications, see [Net::Async::Kubernetes](https://metacpan.org/pod/Net::Async::Kubernetes) which builds on top of Kubernetes::REST and IO::K8s with IO::Async.

## Installation

```bash
cpanm Kubernetes::REST
```

## Synopsis

```perl
use Kubernetes::REST;

my $api = Kubernetes::REST->new(
    server => { endpoint => 'https://kubernetes.local:6443' },
    credentials => { token => $token },
);

# List pods
my $pods = $api->list('Pod', namespace => 'default');
for my $pod (@{ $pods->items }) {
    say $pod->metadata->name;
}

# Get a specific pod
my $pod = $api->get('Pod', name => 'my-pod', namespace => 'default');

# Create a pod
my $new_pod = $api->create($pod_object);

# Update a pod
my $updated = $api->update($pod);

# Patch a pod (partial update)
my $patched = $api->patch('Pod', 'my-pod',
    namespace => 'default',
    patch     => { metadata => { labels => { env => 'staging' } } },
);

# Patch/replace a resource's status through the /status subresource --
# needed for any kind with a status subresource (built-in or CRD): create(),
# update() and patch() all silently drop the status stanza on those.
my $patched_status = $api->patch_status('Pod', 'my-pod',
    namespace => 'default',
    patch     => { status => { message => 'draining' } },
);
my $put_status = $api->update_status($pod);

# Delete a pod
$api->delete($pod);

# Idempotent create-or-update (works on a typed object or a manifest hashref)
$api->ensure($pod);
$api->ensure({
    apiVersion => 'v1',
    kind       => 'Secret',
    metadata   => { name => 'my-secret', namespace => 'default' },
    stringData => { password => 'hunter2' },
});

# Batch apply
$api->ensure_all(@objects);

# Apply a labeled set and prune anything with that label not in the set
$api->ensure_only(
    label      => 'app.kubernetes.io/component=queen',
    objects    => \@rbac_objects,
    kinds      => [qw(Role RoleBinding ClusterRoleBinding)],
    namespaces => ['default', undef],
);

# Watch for changes
my $rv = $api->watch('Pod',
    namespace => 'default',
    on_event  => sub {
        my ($event) = @_;
        say $event->type . ': ' . $event->object->metadata->name;
    },
);

# Get pod logs (one-shot)
my $text = $api->log('Pod', 'my-pod',
    namespace => 'default',
    tailLines => 100,
);

# Stream pod logs (like kubectl logs -f)
$api->log('Pod', 'my-pod',
    namespace => 'default',
    follow    => 1,
    on_line   => sub {
        my ($event) = @_;
        say $event->line;
    },
);

# Port-forward session (requires duplex-capable IO backend)
my $session = $api->port_forward('Pod', 'my-pod',
    namespace => 'default',
    ports     => [8080, 8443],
    on_frame  => sub {
        my ($channel, $payload) = @_;
        ...
    },
);

# Exec session (requires duplex-capable IO backend)
my $exec = $api->exec('Pod', 'my-pod',
    namespace => 'default',
    command   => ['sh', '-c', 'id'],
    on_frame  => sub {
        my ($channel, $payload) = @_;
        ...
    },
);

# Attach session (requires duplex-capable IO backend)
my $attach = $api->attach('Pod', 'my-pod',
    namespace => 'default',
    container => 'app',
    stdin     => 1,
    stdout    => 1,
    stderr    => 1,
    tty       => 0,
    on_frame  => sub {
        my ($channel, $payload) = @_;
        ...
    },
);
```

## Using kubeconfig

```perl
use Kubernetes::REST::Kubeconfig;

# Uses $KUBECONFIG env var, falls back to ~/.kube/config
my $api = Kubernetes::REST::Kubeconfig->new->api;

# Use a specific kubeconfig and context
my $api = Kubernetes::REST::Kubeconfig->new(
    kubeconfig_path => '/path/to/kubeconfig',
    context_name    => 'my-cluster',
)->api;
```

Supports token auth, client certificates (file and inline base64), exec credential plugins (JSON or YAML output, as kubectl reads it), and in-cluster service account auto-detection. An inline CA (`certificate-authority-data`) is the only CA the connection trusts, with no system or Mozilla CAs added. Boolean fields such as `insecure-skip-tls-verify` are read as kubectl reads them, so `no` and `off` are false.

## In-Cluster (Inside Kubernetes Pods)

When running inside a Kubernetes pod, no configuration is needed. `Kubernetes::REST::Kubeconfig` automatically detects the pod's mounted service account token:

```perl
use Kubernetes::REST::Kubeconfig;

# Works inside a pod - no kubeconfig needed
my $api = Kubernetes::REST::Kubeconfig->new->api;

my $pods = $api->list('Pod', namespace => 'default');
```

If no kubeconfig file is found and the service account token is present at `/var/run/secrets/kubernetes.io/serviceaccount/token`, the client configures itself automatically using the token and the cluster CA certificate.

## HTTP Debugging

The default HTTP backend uses LWP::UserAgent, which supports LWP::ConsoleLogger for inspecting HTTP traffic:

```perl
use LWP::ConsoleLogger::Easy qw(debug_ua);

my $api = Kubernetes::REST->new(
    server      => { endpoint => 'https://kubernetes.local:6443' },
    credentials => { token => $token },
);

# Attach logger to see all HTTP requests/responses
debug_ua($api->io->ua);

$api->list('Pod', namespace => 'default');  # now shows HTTP traffic
```

To use HTTP::Tiny instead:

```perl
use Kubernetes::REST::HTTPTinyIO;

my $api = Kubernetes::REST->new(
    server      => ...,
    credentials => ...,
    io          => Kubernetes::REST::HTTPTinyIO->new,
);
```

## Pluggable IO Architecture

The HTTP transport is decoupled via `Kubernetes::REST::Role::IO`. Implement `call($req)` and `call_streaming($req, $callback)` to plug in any HTTP backend (async, testing, etc.):

```perl
package My::AsyncIO;
use Moo;
with 'Kubernetes::REST::Role::IO';

sub call { ... }
sub call_streaming { ... }
```

## Building Blocks for Async Wrappers

Async wrappers like [Net::Async::Kubernetes](https://metacpan.org/pod/Net::Async::Kubernetes) need access to the request/response pipeline without going through the synchronous convenience methods. The following public methods provide a stable API for this:

- `expand_class($short)` - Resolve short name (e.g., `'Pod'`) to full IO::K8s class
- `build_path($class, %args)` - Build REST API URL path from class metadata; an optional `subresource => 'status'|'log'|'exec'|'attach'|'portforward'` argument appends the subresource segment
- `prepare_request($method, $path, %opts)` - Build HTTP request with auth headers
- `check_response($response, $context)` - Validate HTTP status (throws a `Kubernetes::REST::APIError` on error)
- `inflate_object($class, $response)` - Decode JSON response to typed object
- `inflate_list($class, $response)` - Decode JSON response to typed list
- `process_watch_chunk($class, \$buf, $chunk)` - Parse NDJSON watch stream
- `process_log_chunk(\$buf, $chunk)` - Parse plain-text log stream
- `prepare_discovery_requests` / `absorb_discovery(%responses)` - Read discovery (`GET /api`, `GET /apis`) through your own event loop and hand the responses back

```perl
# Example: async log streaming
my $class = $rest->expand_class('Pod');
my $path = $rest->build_path($class,
    name        => $name,
    namespace   => $ns,
    subresource => 'log',
);
my $req = $rest->prepare_request('GET', $path, parameters => { follow => 'true' });

# Execute through your own event loop
my $buffer = '';
$async_http->request($req->url, sub {
    my ($chunk) = @_;
    for my $event ($rest->process_log_chunk(\$buffer, $chunk)) {
        say $event->line;
    }
});
```

## CLI Tools

### kube_client

Interactive CLI for Kubernetes CRUD operations:

```bash
kube_client get Pod -n default
kube_client get Pod my-pod -n default
kube_client create -f pod.json
kube_client delete Pod my-pod -n default

# Raw call by API group and operation id
kube_client raw Core ReadNamespacedPod namespace=default name=my-pod
```

### kube_watch

Watch Kubernetes resources for changes in real-time:

```bash
# Watch all pods across all namespaces
kube_watch Pod

# Watch pods in a specific namespace
kube_watch Pod -n default

# Filter by event type
kube_watch Pod -T ADDED,DELETED

# Filter by label
kube_watch Deployment -n production -l app=web

# JSON output for piping
kube_watch Pod -o json | jq '.object.metadata.name'

# Custom timestamp format
kube_watch Pod -F time      # 14:23:01
kube_watch Pod -F iso       # 2025-02-12T14:23:01+0100
```

### kube_crd2class

Generate typed IO::K8s classes from a CustomResourceDefinition, one class per
modeled structure for every served version:

```bash
# Print the class source to STDOUT
kube_crd2class -f crontabs.crd.yaml

# Choose the base package and write .pm files into a directory tree
kube_crd2class -f crontabs.crd.yaml -n My::K8s -d generated/

# Take the CRD a live cluster already serves for a Kind
kube_crd2class --from_cluster CronTab
```

### kube_test_minikube

Bring up a throwaway minikube cluster and run the live test suite (or any
command) against it. minikube is downloaded on first use (checksum verified)
into `~/.cache/kube_test_minikube`; the cluster gets its own kubeconfig file,
so `~/.kube/config` is never read or written. The same runner serves all
sibling distributions: it exports `KUBECONFIG`,
`TEST_KUBERNETES_REST_KUBECONFIG` (this client and Net::Async::Kubernetes) and
`TEST_IO_K8S_KUBECONFIG` (IO::K8s) for the command it runs.

```bash
# Run the whole suite live (cluster stays up for the next run)
kube_test_minikube prove -lr t/

# One script, then stop the cluster
kube_test_minikube --stop perl t/11_watch_live.t

# Extra gate name for another distribution
kube_test_minikube -e TEST_MY_DIST_KUBECONFIG prove -lr t/

# Just bring it up and print the exports for your shell
eval "$(kube_test_minikube)"

# Tear it down completely
kube_test_minikube --delete
```

## Custom Resource Definitions (CRDs)

Register your own CRD classes and use them with the same API:

```perl
use My::StaticWebSite;

my $api = Kubernetes::REST->new(
    server      => ...,
    credentials => ...,
    resource_map => {
        StaticWebSite => '+My::StaticWebSite',
    },
);

my $site = $api->new_object(StaticWebSite =>
    metadata => { name => 'my-blog', namespace => 'default' },
    spec     => { domain => 'blog.example.com', replicas => 2 },
);
my $created = $api->create($site);
```

See `Kubernetes::REST::Example` for full CRD documentation including AutoGen from cluster OpenAPI specs.

## Features

- **Simple API**: `list()`, `get()`, `create()`, `update()`, `patch()`, `patch_status()`, `update_status()`, `delete()`, `ensure()`, `ensure_all()`, `ensure_only()`, `watch()`, `log()`, `port_forward()`, `exec()`, `attach()`
- **Idempotent apply**: `ensure()` / `ensure_all()` / `ensure_only()` for declarative create-or-update with 404/409 race-condition handling; accepts typed objects or manifest hashrefs
- **Kubeconfig support**: Token auth, client certs, exec credential plugins, in-cluster service account auto-detection
- **Pluggable HTTP backend**: LWP::UserAgent (default), HTTP::Tiny, or custom
- **HTTP debugging**: the LWP backend exposes its user agent, so LWP::ConsoleLogger (optional, not installed with this distribution) can be attached
- **Patch support**: Strategic merge patch, JSON merge patch (RFC 7396), JSON patch (RFC 6902)
- **Status subresource**: `patch_status()` / `update_status()` write through `/status` -- required for any built-in kind or CRD with a status subresource, since `create()`/`update()`/`patch()` silently drop the status stanza on those
- **Watch API**: Stream resource changes with resumable watches via resourceVersion tracking
- **Pod Log API**: Retrieve or stream pod logs with `log()`, supports follow, tailLines, container selection, and more
- **Pod Port-Forward API**: `port_forward()` request/session API for duplex-capable backends
- **Pod Exec API**: `exec()` request/session API for duplex-capable backends
- **Pod Attach API**: `attach()` request/session API for duplex-capable backends
- **Automatic URL building**: Uses IO::K8s class metadata to construct proper API endpoints
- **CRD support**: Use custom resource classes with the standard API; `ensure_crd()` installs the CRD for a class and waits until it is served
- **Short class names**: Use `'Pod'` instead of `'IO::K8s::Api::Core::V1::Pod'`
- **Type safety**: All objects are strongly typed using IO::K8s classes
- **CLI tools**: `kube_client` for CRUD, `kube_watch` for live event streaming, `kube_crd2class` for generating classes from CRDs, `kube_test_minikube` for a disposable live test cluster
- **Backwards compatibility**: Deprecated pre-v1 API still works (with warnings)

## See Also

- [Net::Async::Kubernetes](https://metacpan.org/pod/Net::Async::Kubernetes) - Async Kubernetes client for IO::Async
- [IO::K8s](https://metacpan.org/pod/IO::K8s) - Kubernetes resource classes
- [LWP::ConsoleLogger](https://metacpan.org/pod/LWP::ConsoleLogger) - HTTP traffic debugging

## Links

- [CPAN](https://metacpan.org/pod/Kubernetes::REST)
- [Kubernetes API Documentation](https://kubernetes.io/docs/reference/generated/kubernetes-api/v1.37/)

## License

Apache 2.0

## Authors

- Torsten Raudssus (GETTY) - Current maintainer
- Jose Luis Martinez Torres (JLMARTIN) - Original author
