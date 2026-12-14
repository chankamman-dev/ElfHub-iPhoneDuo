from pathlib import Path
import re, json, shutil, sys

def generate(up, dest):
    root = up/'project/app/src/main'
    src = (root/'java/io/github/elfhub/GameCatalog.kt').read_text(encoding='utf-8')
    entries = src.split('val entries:')[1].split('val ai6Entries:')[0].split('ElfCatalogEntry(')[1:]
    data = []
    dest.mkdir(parents=True,exist_ok=True)
    for item in entries:
        def field(key):
            m = re.search(r'\b'+key+r' = ("(?:\\.|[^"\\])*"|\d+|null)',item)
            assert m, key
            return json.loads(m[1])
        def strings(key):
            part = item.split(key+' = listOf(')[1].split(')')[0]
            return [json.loads(x) for x in re.findall(r'"(?:\\.|[^"\\])*"',part)]
        row = {k:field(k) for k in ['id','titleZh','titleJa','year','width','height','summaryZh','ai5GameId','coverResName']}
        row.update(tags=strings('tags'),keywords=strings('matchKeywords'),engine=6 if 'ElfEngine.AI6WIN' in item else 5)
        data.append(row)
        shutil.copy(root/'res/drawable-nodpi'/(row['coverResName']+'.webp'),dest)
    assert len(set(x['id'] for x in data))==len(data)==44 and sum(x['engine']==6 for x in data)==14
    (dest/'Catalog.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
    shutil.copytree(root/'assets/licenses',dest/'Licenses',dirs_exist_ok=True)
    shutil.copy(up/'ai5_engine/ai5-sdl2/LICENSE',dest/'Licenses/GPL-2.0')
    icons=dest.parent/'Assets.xcassets/AppIcon.appiconset'
    icons.mkdir(parents=True,exist_ok=True)
    (icons/'Contents.json').write_text(json.dumps(dict(images=[dict(filename='Icon.png',idiom='universal',platform='ios',size='1024x1024')],info=dict(author='xcode',version=1))))
    print('Catalog OK, 44 unique titles')
if __name__ == '__main__':
    generate(Path(sys.argv[1] if len(sys.argv)>1 else 'upstream'),Path('build/Resources'))
