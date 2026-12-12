// mkextentfile (macOS): create a fully allocated file and print its physical
// extents.
//
// The file lives in the unencrypted APFS volume "Linux" inside the iPadOS
// container. Linux later maps exactly these extents of the NVMe namespace with
// dm-linear (initramfs/a12z-dmlinear), so it never writes through APFS.
//
//   mkextentfile <path> <bytes>   allocate (contiguous where possible), set the
//                                 size, write a 4 KiB marker every GiB, print
//                                 the extents. <path> must not exist.
//   mkextentfile <path>           only print the extents of an existing file
//
// Output: one line "ext <file_off> <len> <dev_off>" per extent (bytes, in file
// order), then "total <n>". dev_off is relative to the APFS physical store
// (F_LOG2PHYS_EXT), not to the whole disk.
//
// Marker: a 4 KiB block that starts with "A12Z-EXT <file_off>\n" at every GiB
// of the file. a12z-dmlinear uses the markers that survive to check a mapping
// before trusting it.
//
// Build: clang -O2 -Wall -o mkextentfile mkextentfile.c
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define GIB (1024ULL * 1024 * 1024)

static int dump(int fd, off_t size) {
    off_t off = 0;
    int n = 0;
    while (off < size) {
        struct log2phys l = { 0 };
        l.l2p_contigbytes = size - off;
        l.l2p_devoffset = off;
        if (fcntl(fd, F_LOG2PHYS_EXT, &l) < 0) {
            fprintf(stderr, "F_LOG2PHYS_EXT at %lld: %s\n", (long long)off, strerror(errno));
            return -1;
        }
        if (l.l2p_contigbytes <= 0) {
            fprintf(stderr, "no mapping at %lld\n", (long long)off);
            return -1;
        }
        printf("ext %lld %lld %lld\n", (long long)off, (long long)l.l2p_contigbytes,
               (long long)l.l2p_devoffset);
        off += l.l2p_contigbytes;
        n++;
    }
    printf("total %d\n", n);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <path> [bytes]\n", argv[0]);
        return 2;
    }
    if (argc == 2) {
        int fd = open(argv[1], O_RDONLY);
        struct stat st;
        if (fd < 0 || fstat(fd, &st) < 0) { perror(argv[1]); return 1; }
        return dump(fd, st.st_size) ? 1 : 0;
    }
    off_t size = strtoull(argv[2], NULL, 0);
    int fd = open(argv[1], O_RDWR | O_CREAT | O_EXCL, 0644);
    if (fd < 0) { perror(argv[1]); return 1; }
    // One F_PREALLOCATE for the full size fails with ENOSPC on a volume with
    // a quota (1 GiB works), so allocate in 1 GiB steps from the physical end
    // of the file, contiguous where possible.
    off_t done = 0;
    while (done < size) {
        off_t step = size - done < (off_t)GIB ? size - done : (off_t)GIB;
        fstore_t fs = { F_ALLOCATECONTIG | F_ALLOCATEALL, F_PEOFPOSMODE, 0, step, 0 };
        if (fcntl(fd, F_PREALLOCATE, &fs) < 0) {
            fs.fst_flags = F_ALLOCATEALL;
            if (fcntl(fd, F_PREALLOCATE, &fs) < 0) {
                fprintf(stderr, "F_PREALLOCATE at %lld: %s\n", (long long)done, strerror(errno));
                return 1;
            }
        }
        done += fs.fst_bytesalloc ? fs.fst_bytesalloc : step;
    }
    fprintf(stderr, "allocated %lld bytes\n", (long long)done);
    // Slow: APFS zero-fills the space. The author's 73 GB file took 1 h 42 min
    // over USB High-Speed (about 11.5 MB/s).
    if (ftruncate(fd, size) < 0) { perror("ftruncate"); return 1; }
    char blk[4096];
    for (off_t o = 0; o < size; o += GIB) {
        memset(blk, 0, sizeof blk);
        snprintf(blk, sizeof blk, "A12Z-EXT %lld\n", (long long)o);
        if (pwrite(fd, blk, sizeof blk, o) != (ssize_t)sizeof blk) { perror("pwrite"); return 1; }
    }
    if (fcntl(fd, F_FULLFSYNC) < 0) perror("F_FULLFSYNC");
    return dump(fd, size) ? 1 : 0;
}
