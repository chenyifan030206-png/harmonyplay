import freemarker.template.*;
import java.nio.file.*;
import java.util.*;
import java.io.*;

class EmptyBaseline {
    private final Configuration engine = new Configuration(Configuration.VERSION_2_3_34);
    private final Map<String,Object> args = new HashMap<>();
    private final Path templates, out;
    private final String project="project/New Project/code template/";
    private final String mod="module/New Module/code template/";
    private final String ability="ability/Empty Ability/code template/";
    private final String main="entry/src/main/";
    private final String res=main+"resources/base/";

    EmptyBaseline(Path ide, Path out) throws IOException {
        this.out=out;
        templates=ide.resolve("plugins/openharmony/lib/templates");
        engine.setDirectoryForTemplateLoading(templates.toFile());
        engine.setDefaultEncoding("UTF-8");
        args.put("compareApiVersionGte",(TemplateMethodModelEx) list ->
            Integer.parseInt(list.get(0).toString())>=Integer.parseInt(list.get(1).toString()));
        args.put("targetSdkVersion","26.0.0");
        args.put("compileSdkVersion","26.0.1");
        args.put("compatibleApiVersion","6.1.1(24)");
        args.put("compatibleBaseApi","24");
        args.put("modelVersion","26.0.1");
        args.put("apiType","stageMode");
        args.put("templateName","Empty Ability");
        args.put("projectType","Application");
        args.put("projectName","Empty450");
        args.put("bundleName","com.example.hpbaseline");
        args.put("deviceTypes","\"phone\"");
        args.put("moduleName","entry");
        args.put("moduleType","entry");
        args.put("abilityName","EntryAbility");
        args.put("abilityFileNameExt","ets");
        args.put("currentProductName","default");
        for(String k:List.of("supportHos","isApplication","visible","hasSkill"))args.put(k,true);
        for(String k:List.of("isCrossPlatform","addObfuscationConfig","isInstallationFree","createOhosTest"))args.put(k,false);
    }
    String render(String name) throws Exception {
        var writer=new StringWriter();
        engine.getTemplate(name+".ftl").process(args,writer);
        return writer.toString();
    }
    Path target(String path) throws IOException {
        var file=out.resolve(path);
        Files.createDirectories(file.getParent());
        return file;
    }
    void put(String path,String text) throws IOException { Files.writeString(target(path),text,StandardOpenOption.CREATE_NEW); }
    void copy(String path,String src) throws IOException { Files.copy(templates.resolve(src),target(path)); }
    void generate() throws Exception {
        Files.createDirectory(out);
        var modules=render(mod+"project-build-profile.json5");
        put("build-profile.json5",render(project+"build-profile.json5").replaceFirst("(?s)\"modules\".*$",modules.substring(modules.indexOf("\"modules\""))));
        put("entry/build-profile.json5",render(mod+"module-build-profile.json5"));
        put("hvigor/hvigor-config.json5",render(project+"hvigor/hvigor-config.json5"));
        copy("hvigorfile.ts",project+"hvigorfile.ts");
        copy("entry/hvigorfile.ts",mod+"hvigorfile.ts");
        // Production entry only, no unit-test modules or corresponding registry dependencies.
        args.put("hypiumVersion","");args.put("hamockVersion","");
        put("oh-package.json5",render(project+"oh-package.json5").replaceFirst("(?s)\"devDependencies\".*$","\"devDependencies\":{}\n}"));
        put("entry/oh-package.json5",render(mod+"oh-package.json5"));
        put("AppScope/app.json5",render(project+"AppScope/app.json5"));
        put("AppScope/resources/base/element/string.json",render(project+"AppScope/res/element/string.json"));
        for(String f:List.of("layered_image.json","background.png","foreground.png"))
            copy("AppScope/resources/base/media/"+f,project+"AppScope/res/media/"+f);
        var manifest=render(ability+"src/stageMode/common/ets/module.json5");
        put(main+"module.json5",render(mod+"module.json5").replaceFirst("(?s)\"abilities\".*$",
            java.util.regex.Matcher.quoteReplacement(manifest.substring(manifest.indexOf("\"abilities\"")))));
        String stage=ability+"src/stageMode/traditionalCode/ets/";
        copy(main+"ets/pages/Index.ets",stage+"pages/Index11.ets");
        put(main+"ets/entryability/EntryAbility.ets",render(stage+"MainAbility/MainAbility_kit_dark.ets"));
        copy(res+"media/startIcon.png","ability/common/media/startIcon.png");
        copy(res+"profile/main_pages.json",ability+"res/profile/main_pages.json");
        for(String f:List.of("color","float"))put(res+"element/"+f+".json",render(ability+"res/element/"+f+".json"));
        var strings=Files.readString(templates.resolve(mod+"res/element/string.json"));
        var extra=render(ability+"res/element/string.json");
        put(res+"element/string.json",strings.substring(0,strings.indexOf(']'))+","+extra.substring(extra.indexOf('[')+1));
    }
    public static void main(String[] input) throws Exception {
        new EmptyBaseline(Path.of(input[0]),Path.of(input[1])).generate();
    }
}
