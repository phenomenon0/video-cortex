#version 300 es
// Dry-brush bristle skips
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-10-dry-brush-bristle-skips
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

float cloud(vec2 p) {
    float n=0., weight=.53;
    for(int i=0;i<5;i++) {
        n+=weight*noise2(p);
        p=mat2(1.67,1.21,-1.21,1.67)*p+vec2(5.1,7.6);
        weight*=.48;
    }
    return n;
}

float inside(float d) {
    float w=max(.0001,.65*fwidth(d));
    return 1.-smoothstep(-w,w,d);
}

vec2 coord() {
    return (gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,uResolution.y);
}

mat2 rotate(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

float pulpHeight(vec2 p) {
    vec2 warp=vec2(noise2(p*45.),noise2(p*43.+4.))*.007;
    vec2 q=rotate(.51)*(p+warp);
    float pits=noise2(q*vec2(148.,213.));
    float hills=cloud((p+warp)*63.);
    return .49*hills+.31*pits+.20*noise2(q*vec2(326.,558.));
}

float strands(vec2 p) {
    vec2 q=p*112.;
    ivec2 cell=ivec2(floor(q));
    float fiber=0.;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        ivec2 id=cell+ivec2(x,y);
        vec2 v=q-vec2(id)-vec2(hashCell(id),hashCell(id+19));
        float angle=6.28*hashCell(id+53);
        vec2 local=rotate(angle)*v;
        local.y+=.16*local.x*local.x;
        float d=length(vec2(max(abs(local.x)-.46,0.),local.y));
        fiber=max(fiber,(1.-smoothstep(.018,.083,d))*(.2+.8*hashCell(id+73)));
    }
    return fiber;
}

uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;

float bell(float x){return exp(-x*x);}
float path(float t){return -.244+.38*t+.217*sin(3.83*t);}
float spread(float t){return .085+.031*sin(4.*t)-.042*smoothstep(.71,1.,t);}
float tuft(float v){return noise2(vec2(15.*v,2.3));}
float endShape(float v){
    return .022*v*v+.031*(tuft(v)-.5)+.016*(noise2(vec2(v*76.,8.))-.5);
}
// Each track is indexed across the compressed fan. The sheet is stationary.
float stroke(vec2 p,float h,float front,bool blue,out float load){
    float t=clamp((p.x+.55)/1.10,0.,1.);
    float y=blue?path(t):-.036-.19*t+.09*sin(4.2*t-.36);
    float w=blue?spread(t):.081+.021*sin(4.8*t)-.047*smoothstep(.62,1.,t);
    float v=(p.y-y)/w;
    float s=blue?3.:27.;
    float f=v+.035*sin(6.*t+2.*v)+.023*noise2(vec2(5.*t,6.*v+s));
    float cl=noise2(vec2(t*3.+s,f*12.));
    float hairs=noise2(vec2(8.*t+s,68.*f));
    float fine=noise2(vec2(t*19.,117.*f+s));
    float edge=1.-abs(v)+.093*(cl-.5)+.046*(hairs-.5);
    float start=p.x+.55-endShape(v);
    float stop=front+endShape(v)+.004-p.x;
    float mask=inside(-min(min(start,stop),w*edge));
    load=.43*cl+.34*hairs+.23*fine+.186-.317*t-.12*v*v-.11*smoothstep(.82,1.,t);
    return mask*smoothstep(.32,.49,load+.84*(h-.5));
}
vec3 brush(vec2 p,float t,vec3 c){
    vec2 base=vec2(1.10*t-.55,path(t));
    float angle=.38+.31*cos(t*3.83);
    vec2 q=rotate(-angle)*(p-base);
    float x=q.x;
    // The toe is cut along a vertical section of the stroke, then
    // blends into the perpendicular cross section of the socket.
    float reach=p.x-base.x;
    float a=clamp(mix(reach,x,smoothstep(.045,.202,x))/.246,0.,1.);
    float track=clamp((p.x+.55)/1.10,0.,1.);
    float contact=(p.y-path(track))/spread(track);
    float width=mix(spread(t)*cos(angle),.058,a*a*(3.-2.*a));
    float bend=smoothstep(.0,.103,reach);
    float v=mix((p.y-mix(path(track),base.y+reach*tan(angle),bend))
                /mix(spread(track),spread(t),bend),q.y/width,smoothstep(.03,.17,reach));
    float f=v+.021*sin(5.*v+3.*a)+.017*noise2(vec2(a*3.,v*7.));
    float cl=tuft(f);
    float hair=noise2(vec2(78.*f,a*3.));
    float grain=noise2(vec2(f*135.,a*7.));
    float tip=endShape(clamp(contact,-1.12,1.12));
    float d=max(tip-reach,(abs(v)-1.)*width-.006*(cl-.5)*(1.-a)-.003*(hair-.5)*(1.-a));
    float rise=smoothstep(.0,.52,reach);
    float key=uLightMode==2?1.5:uLightMode==3?.72:1.;
    float blur=.005+.065*rise*key;
    float shadow=max(mix(tip,0.,smoothstep(.0,.04,reach))-reach,abs(v*width+.003+.089*rise*key)-width);
    c*=.48+.52*smoothstep(-blur,blur,shadow);
    float r=sqrt(max(0.,1.-v*v));
    float light=.34+.64*r+.24*v;
    vec3 br=mix(vec3(.26,.105,.038),vec3(.98,.74,.45),.33*cl+.47*hair+.2*grain);
    br*=light*(.75+.27*cl);
    br+=.2*bell((a-.57-.11*v)/.15)*hair;
    float wet=1.-smoothstep(.26,.62,a+.18*(cl-.5)+.12*(hair-.5));
    br=mix(br,vec3(.021,.077,.117)*light+vec3(.65,.82,.99)*(.084*hair+.066*grain+.48*bell((a-.22-.055*cl)/.073)*grain*hair)*r,wet);
    br*=1.-.62*exp(-abs(x-.246)*140.);
    float seam=abs(x-.256);
    float dent=abs(x-.462);
    float u=q.y/.058+.05*sin(440.*x)*bell(dent/.028)+.012*(grain-.5);
    u+=.11*sin(angle)+(uLightMode==2?.26:uLightMode==3?-.27:0.);
    float spec=.16+.69*bell((u-.42)/.35)+.41*bell((u+.82)/.10)+.13*bell((u+.42)/.21);
    spec+=.12*bell((u-.7)/.055)+.11*bell((u+.03)/.025);
    spec*=.95+.08*noise2(q*vec2(68.,1300.));
    spec+=.14*bell((seam-.003)/.002)-.24*bell(seam/.002);
    spec-=.28*bell(dent/.003)+.24*bell((dent-.018)/.003);
    vec3 metal=vec3(.98,.99,1.)*max(.041,spec)+vec3(.085,.042,.01)*(1.-r);
    vec3 wood=vec3(.29,.064,.024)*(.4+.8*r)*(.76+.4*grain)+.34*bell((v-.48)/.16);
    vec3 body=mix(br,metal,inside(.246-x));
    body=mix(body,wood,inside(.504-x));
    return mix(c,body,inside(d));
}
void main(){
    vec2 p=coord();
    if(uCamMode==1)p=p*.42+vec2(.106,.172);
    float h=pulpHeight(p)+.076*strands(p);
    float t=.5-.5*cos(6.2831853*fract(uTime/3.+.883));
    float a,b;
    float gold=stroke(p,h,.558,false,a);
    float ink=stroke(p,h,t*1.1-.55,true,b);
    float relief=h+.19*gold+.27*ink;
    vec2 slope=vec2(dFdx(relief),dFdy(relief))*min(uResolution.x,uResolution.y)*.0024;
    vec3 n=normalize(vec3(-slope,1.));
    vec3 l=normalize(uLightMode==2?vec3(-1.,.24,.2):uLightMode==3?vec3(.2,1.,.5):vec3(-.46,.73,1.));
    float diffuse=dot(n,l)-l.z;
    vec3 paper=vec3(.936,.898,.805)+.061*(h-.5);
    vec3 rust=vec3(.787,.309,.099)+(.57-a)*vec3(.1,.23,.12);
    vec3 navy=vec3(.043,.163,.226)+(.58-b)*vec3(.08,.19,.21);
    vec3 c=mix(mix(paper,rust,gold),navy,ink);
    c*=1.+.52*diffuse;
    c+=vec3(.73,.84,.95)*ink*(.095*(h-.42)+.043*(noise2(p*413.)-.5));
    c+=gold*(.08*(h-.5));
    c+=ink*.13*max(diffuse,0.);
    c=brush(p,t,c);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(clamp(c,.018,.99),1.);
}
