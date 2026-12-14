#include "Bridge.h"
#include <archive.h>
#include <archive_entry.h>
#include <sys/stat.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>

// Establish the process filesystem encoding before starting any background workers.
// libarchive converts ZIP metadata through the active C locale, independent of Swift.
void elf_archive_init(void) {
    if (!setlocale(LC_CTYPE,"en_US.UTF-8") && !setlocale(LC_CTYPE,"UTF-8"))
        fprintf(stderr,"No UTF-8 locale available for archive paths\n");
}

// Extract only ordinary files into a new private staging directory. No symlinks,
// hard links, absolute paths, parent traversal, or replacement of earlier entries.
static int make_dir(const char *s) {
    struct stat st;
    return mkdir(s,0700)==0 || (errno==EEXIST && !lstat(s,&st) && S_ISDIR(st.st_mode));
}
static int unpack_entry(struct archive *ar,struct archive_entry *e,const char *base,int64_t *budget) {
    const char *path = archive_entry_pathname_utf8(e);
    if (!path) path = archive_entry_pathname(e);
    if (!path || !*path || strchr(path,':') || *path=='/' || *path=='\\' ||
        archive_entry_symlink(e) || archive_entry_hardlink(e)) return -1;
    char name[PATH_MAX], out[PATH_MAX];
    if (strlen(path)>=sizeof name || strlen(base)>=sizeof out) return -1;
    strcpy(name,path);
    strcpy(out,base);
    int dir = archive_entry_filetype(e)==AE_IFDIR;
    if (!dir && archive_entry_filetype(e)!=AE_IFREG) return -1;
    char *cursor=name, *part;
    while ((part=strsep(&cursor,"/\\"))!=NULL) {
        if (!*part || !strcmp(part,".")) continue;
        if (!strcmp(part,"..")) return -1;
        if (strlen(part)+strlen(out)+2>sizeof out) return -1;
        strcat(out,"/");
        strcat(out,part);
        if ((cursor || dir) && !make_dir(out)) return -1;
    }
    if (dir) return 0;
    if (archive_entry_size(e)>*budget) return -2;
    int fd=open(out,O_CREAT|O_EXCL|O_NOFOLLOW|O_WRONLY,0600);
    if (fd<0) return -1;
    char buf[65536];
    ssize_t n;
    int status=0;
    while ((n=archive_read_data(ar,buf,sizeof buf))>0) {
        if ((*budget-=n)<0) { status=-2; break; }
        if (write(fd,buf,n)!=n) { status=-1; break; }
    }
    if (close(fd) || n<0) return -1;
    return status;
}
int elf_unpack(const char *source,const char *destination,int64_t budget) {
    struct archive *ar=archive_read_new();
    if (!ar) return -1;
    archive_read_support_filter_gzip(ar);
    archive_read_support_filter_xz(ar);
    archive_read_support_format_7zip(ar);
    archive_read_support_format_rar(ar);
    archive_read_support_format_rar5(ar);
    archive_read_support_format_zip(ar);
    archive_read_support_format_iso9660(ar);
    archive_read_support_format_tar(ar);
    int rc=-1;
    if (archive_read_open_filename(ar,source,65536)==ARCHIVE_OK) {
        struct archive_entry *entry;
        unsigned count=0;
        for (;;) {
            int next=archive_read_next_header(ar,&entry);
            if (next==ARCHIVE_EOF) { rc=count?0:-1; break; }
            if (next!=ARCHIVE_OK || ++count>250000) {
                fprintf(stderr,"Archive header error %d: %s\n",next,archive_error_string(ar) ?: "entry limit");
                rc=-1; break;
            }
            rc=unpack_entry(ar,entry,destination,&budget);
            if (rc) break;
        }
    }
    archive_read_free(ar);
    return rc;
}

static int add_tree(struct archive *ar, const char *base, const char *path) {
    DIR *dir=opendir(path);
    if (!dir) return -1;
    int rc=0;
    struct dirent *de;
    while ((de=readdir(dir))) {
        if (!strcmp(de->d_name,".") || !strcmp(de->d_name,"..")) continue;
        char item[PATH_MAX];
        struct stat st;
        if (snprintf(item,sizeof item,"%s/%s",path,de->d_name)>=(int)sizeof item ||
            lstat(item,&st)) { rc=-1; break; }
        if (S_ISDIR(st.st_mode)) rc=add_tree(ar,base,item);
        else if (S_ISREG(st.st_mode)) {
            int fd=open(item,O_RDONLY|O_NOFOLLOW);
            if (fd<0) { rc=-1; break; }
            struct archive_entry *e=archive_entry_new();
            archive_entry_set_pathname(e,item+strlen(base)+1);
            archive_entry_set_filetype(e,AE_IFREG);
            archive_entry_set_perm(e,0600);
            archive_entry_set_size(e,st.st_size);
            if (archive_write_header(ar,e)!=ARCHIVE_OK) {
                fprintf(stderr,"ZIP header: %s\n",archive_error_string(ar) ?: "invalid header");
                rc=-1;
            }
            char buf[32768];
            ssize_t n=0;
            off_t total=0;
            while (!rc && (n=read(fd,buf,sizeof buf))>0) {
                if (archive_write_data(ar,buf,n)!=n) rc=-1;
                total+=n;
            }
            if (n<0 || total!=st.st_size || archive_write_finish_entry(ar)!=ARCHIVE_OK) rc=-1;
            archive_entry_free(e);
            close(fd);
        } else rc=-1;
        if (rc) break;
    }
    closedir(dir);
    return rc;
}
int elf_zip(const char *source,const char *destination) {
    struct archive *ar=archive_write_new();
    if (!ar) return -1;
    int rc=-1;
    if (!archive_write_set_format_zip(ar) &&
        !archive_write_set_format_option(ar,"zip","hdrcharset","UTF-8") &&
        !archive_write_open_filename(ar,destination)) {
        rc=add_tree(ar,source,source);
        if (archive_write_close(ar)) rc=-1;
    }
    if (rc) fprintf(stderr,"ZIP output: %s (%s)\n",archive_error_string(ar) ?: "I/O failure",strerror(errno));
    archive_write_free(ar);
    return rc;
}
