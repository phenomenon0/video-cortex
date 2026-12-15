#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-14-melting
// A thawing piece of ice on veined slate, with trapped air and a shallow melt pool.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
precision highp int;
uniform int uCamMode,uLightMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float gauss(float v) { return exp(-v*v); }

float pixel() { return 2.0/min(uResolution.x,uResolution.y); }

vec2 screen() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }

float inside(float d) { return 1.0-smoothstep(-.65*pixel(),.65*pixel(),d); }

float box(vec2 p,vec2 halfSize,float radius) {
    vec2 d=abs(p)-halfSize+radius;
    return length(max(d,0.0))+min(max(d.x,d.y),0.0)-radius;
}

float level,m,h,w,b,rad;
vec3 key;
float sat(float x){return clamp(x,0.,1.);}
float foot(vec2 p){return box(p,vec2(w,b)-.046,rad-.04);}
float ice(vec3 p){
    float y=p.y;
    p.x+=.036*y+.017*sin(5.*p.z+3.*y);
    p.z+=.012*sin(6.*p.x-3.*y);
    float top=h+.021*p.z-.046*gauss(length(p.xz-vec2(-.09,.07))/.215);
    float bevel=rad+.027*sin(5.*p.x-4.*p.z+2.*y);
    vec3 q=abs(p-vec3(0,top*.5,0))-vec3(w,top*.5,b)+bevel;
    float d=length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-bevel;
    float edge=smoothstep(.001,.11,y);
    float scallop=noise2(p.xz*6.+vec2(1.8,-3.4)*y);
    return d+edge*(.025*(scallop-.46)+.005*(noise2(17.*p.xy+9.*p.z)-.5)
        +.035*gauss((y-.082)/.054));
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00055,0);
    vec3 n=vec3(ice(p+e.xyy)-ice(p-e.xyy),ice(p+e.yxy)-ice(p-e.yxy),ice(p+e.yyx)-ice(p-e.yyx));
    vec2 v=p.xz*44.+p.y*vec2(17.,-23.);
    return normalize(n+.000023*(vec3(noise2(v),noise2(v+6.),noise2(v+11.))-.5));
}
vec3 studio(vec3 r){
    vec3 c=mix(vec3(.009,.018,.029),vec3(.38,.61,.79),smoothstep(-.05,.93,r.y));
    c+=vec3(.72,.92,1.)*3.2*smoothstep(.71,.91,dot(r,key));
    c+=vec3(1.,.91,.74)*4.*smoothstep(.93,.96,dot(r,normalize(vec3(.84,.23,-.51))));
    c+=vec3(.75,.9,1.)*5.*gauss((r.x+.38*r.z+.48)/.072)*smoothstep(.12,.35,r.y);
    c*=1.-.93*smoothstep(.73,.82,dot(r,normalize(vec3(.2,.35,.89))));
    return c;
}
vec3 slate(vec2 p){
    vec2 v=mat2(.99,-.14,.14,.99)*p;
    float depth=dot(p,vec2(.5,.866));
    float focus=gauss(depth*.87);
    v.y+=.15*fbm(p*2.);
    float strata=fbm(v*vec2(4.,10.));
    float grain=fbm(v*vec2(95.,148.));
    float vein=abs(fbm(v*vec2(1.2,3.)+.23*strata)-.56);
    vec3 c=vec3(.044,.041,.039)*(.45+strata*strata*.9+grain*grain*1.3);
    c+=vec3(.067,.051,.037)*gauss(vein/.009)*grain;
    float shadow=box(p+key.xz*.31,vec2(.52,.45),.19);
    c=mix(vec3(.029,.032,.036),c,focus);
    c*=.46+.68*gauss((dot(p,vec2(.83,-.52))+.48)/.98);
    c+=vec3(.067,.079,.093)*gauss((p.x+1.65)/.94)*smoothstep(.18,2.,-depth);
    return c*(.36+.64*smoothstep(-.12,.32,shadow))*(.21+.79*smoothstep(-.04,.23,foot(p)));
}
vec3 inclusions(vec3 p,vec3 r,float span,vec3 col){
    vec3 core=vec3(-.046,.348,.018);
    float t=clamp(dot(core-p,r),0.,span);
    vec3 q=p+t*r-core;
    float cloud=gauss(length(q*vec3(4.,5.,5.)))*min(1.,span*2.);
    col=mix(col,vec3(.61,.85,.94),cloud*(.045+.42*fbm(q.xy*30.+q.z*21.)));
    // Thin internal cleavage sheets, bounded by the freezing front.
    for(int i=0;i<9;i++){
        vec2 id=vec2(i,24);
        vec3 a=core+vec3(hash(id)-.5,hash(id+1.)-.5,hash(id+2.)-.5)*.43;
        vec3 n=normalize(vec3(hash(id+3.)-.5,hash(id+4.)-.5,hash(id+5.)-.5));
        float k=dot(r,n); if(abs(k)<.00001)continue;
        float s=dot(a-p,n)/k;
        if(s>0. && s<span){
            vec3 u=p+r*s-a;
            vec2 v=vec2(dot(u,normalize(cross(n,vec3(0,1,0)))),u.y);
            float wave=fbm(v*22.);
            float dist=length(u)+.077*(wave-.5)-.167;
            col+=vec3(.69,.92,1.)*(gauss(dist/.0016)*.32*smoothstep(.31,.65,wave)+smoothstep(.001,.022,-dist)*(.025+.74*gauss(k/.25))*wave
                *(noise2(v*vec2(390.,36.)+wave*2.)+.14));
        }
    }
    for(int i=0;i<175;i++){
        vec2 id=vec2(i,7);
        vec3 a=core+vec3(hash(id)-.5,hash(id+7.8)-.5,hash(id+2.)-.5)*vec3(.54,.44,.42);
        float s=clamp(dot(a-p,r),0.,span);
        vec3 delta=p+s*r-a;
        float size=.0013+.009*pow(hash(id+5.6),5.);
        float d=length(delta);
        float aa=max(.00048,pixel()*(uCamMode==1?.22:.47));
        if(d<size+aa){
            vec3 bn=normalize(delta-r*sqrt(max(0.,size*size-d*d)));
            vec3 look=refract(r,bn,1.309);
            float tir=smoothstep(.70,.81,d/size);
            vec3 bubble=mix(col*.46+.09*studio(look),.42*studio(reflect(r,bn)),tir);
            bubble+=vec3(.84,.93,1.)*1.7*gauss(length(bn-normalize(key-r))/.31);
            col=mix(col,bubble,1.-smoothstep(size-aa,size+aa,d));
        }
    }
    return col;
}
vec3 crystal(vec3 hit,vec3 ray){
    vec3 n=normalAt(hit);
    vec3 r=refract(ray,n,1./1.309);
    vec3 p=hit;
    float travel=0.,first=0.;
    vec3 initial=r;
    for(int j=0;j<4;j++){
        float s=.003;
        for(int i=0;i<58;i++){
            float d=-ice(p+s*r);
            if(d<.00029)break;
            s+=.61*d;
        }
        p+=r*s;
        travel+=s;
        if(j==0)first=s;
        vec3 en=normalAt(p);
        vec3 outRay=refract(r,-en,p.y<level?1.309/1.333:1.309);
        if(dot(outRay,outRay)>.5){r=outRay;break;}
        r=reflect(r,en);
    }
    vec3 c=studio(r);
    if(r.y<-.001)c=mix(c,slate(p.xz-r.xz*p.y/r.y),smoothstep(.0,.16,-r.y));
    c=c*exp(-travel*vec3(.52,.23,.16))+vec3(.012,.036,.048)*min(travel,1.7);
    c=inclusions(hit,initial,first,c);
    return mix(c,studio(reflect(ray,n)),.026+.95*pow(1.-sat(dot(-ray,n)),5.));
}
float pool(vec2 p){
    vec2 q=p-vec2(.12,.02);
    float d=length(q*vec2(.93,1.14))-.817-.205*m;
    return min(d+.37*(fbm(p*2.6)-.48)+.032*(noise2(p*17.)-.5),foot(p)-.105);
}
vec3 scene(vec2 uv){
    vec3 eye=vec3(1.83,1.86,3.18),target=vec3(.078,.231,.0);
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f+(uCamMode==1?.083:.248)*(right*uv.x+cross(right,f)*uv.y));
    float floorT=(level-eye.y)/ray.y;
    float t=2.85;
    for(int i=0;i<76;i++){
        float d=ice(eye+t*ray);
        if(d<.00035||t>=floorT)break;
        t+=d*.69;
    }
    if(t<floorT&&ice(eye+t*ray)<.00055)return crystal(eye+t*ray,ray);
    vec2 p=(eye+floorT*ray).xz;
    vec3 dry=slate(p+ray.xz*(-level/ray.y));
    float d=pool(p);
    if(d>.006)return dry;
    vec2 e=vec2(.002,0);
    vec2 grad=vec2(pool(p+e)-pool(p-e),pool(p+e.yx)-pool(p-e.yx))/.004;
    vec3 n=normalize(vec3(.31*grad.x*gauss(d/.023),1.,.31*grad.y*gauss(d/.023)));
    vec2 outward=vec2(foot(p+e)-foot(p-e),foot(p+e.yx)-foot(p-e.yx))/.004;
    n.xz+=outward*.39*exp(-abs(foot(p)+.019)*32.);
    n=normalize(n);
    vec3 r=reflect(ray,n),ref=studio(r);
    vec3 start=vec3(p.x,level,p.y);
    float s=.001;
    for(int i=0;i<42;i++){
        vec3 a=start+s*r;
        float gap=ice(a);
        if(gap<.0005){ref=crystal(a,r);break;}
        if(s>1.65)break;
        s+=gap*.69;
    }
    ref*=.65+.35*smoothstep(.0,.24,foot(p));
    vec3 wet=mix(.48*slate(p+level*refract(ray,n,.75).xz),ref,.021+.95*pow(1.-sat(-dot(ray,n)),5.));
    wet+=vec3(.18,.21,.23)*gauss((d+.007)/.004)*sat(.36-grad.y);
    return mix(wet,dry,smoothstep(-pixel(),pixel(),d));
}
void main(){
    m=.5+.5*sin(6.2831853*fract(uTime/3.));
    level=.019+.0326*m+m*(1.-m)*(.026-.011*m);
    h=.79-.062*m; w=.49-.014*m; b=.43-.014*m;rad=.111+.067*m;
    key=normalize(uLightMode==2?vec3(-1,.13,.17):uLightMode==3?vec3(-.3,.29,-1.):vec3(-.89,.72,-.34));
    vec2 off=vec2(.24,-.19)*pixel();
    vec3 c=.5*(scene(screen()+off)+scene(screen()-off));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,vec3(.0004),vec3(1)),vec3(1./2.2)),1.);
}
