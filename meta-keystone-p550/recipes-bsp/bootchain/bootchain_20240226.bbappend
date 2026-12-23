# nsign produces the deliverable in do_compile. The vendor recipe marks
# do_install noexec, so make the producing task an explicit deploy dependency.
addtask deploy after do_compile before do_build
