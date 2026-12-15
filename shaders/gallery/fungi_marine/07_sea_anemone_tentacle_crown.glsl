#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi-marine-lib-07-sea-anemone-tentacle-crown
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;


// ---------------------------------------------------------------------------
// Hash & Procedural Noise
// ---------------------------------------------------------------------------
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = p * 2.03 + vec3(13.7, 7.1, 19.3);
        a *= 0.5;
    }
    return v;
}

// Sea anemone tentacle crown. Original study fungi_marine/07, glsl-studies.
// Hash after David Hoskins, smooth union after Inigo Quilez,
// filmic curve after Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float joinD(float a,float b,float k){return min(a,b)-.25*k*sq(sat(1.-abs(a-b)/k));}
float phase,closed;
vec3 local;
float seed,axial,kind;
float angleOf(vec2 v){return atan(v.y,v.x+1e-8);}
float mount(vec3 p){
    float shelf=.45-.16*p.x+.11*p.z-.29*length(p.xz);
    return (p.y-shelf-.39*(fbm3(p*2.9)-.46)-.07*(noise3(p*19.)-.5))*.46;
}
float animal(vec3 p,bool save){
    float y=p.y-.81+.12*closed;
    float r=length(p.xz);
    float a=angleOf(p.xz);
    float lip=length(p.xz*vec2(1.,2.3));
    float top=.04-.39*r*r+.007*sin(34.*a+sin(a*5.)+1.7*sin(r*26.+a*3.))*smoothstep(.07,.23,r)
               -.08*exp(-sq(lip*12.))+.025*exp(-sq((lip-.135)*21.));
    float width=.73-.162*smoothstep(.0,.35,-y)+.23*smoothstep(.42,.85,-y)
                 +.024*sin(5.*a+y*3.)+.012*cos(9.*a)+.01*sin(41.*y+sin(6.*a));
    float body=-joinD(width-r,top-y,.092);
    if(save)kind=1.;
    // Invert a shearing current. The attached disc is stationary.
    float h=length(vec2(max(y,0.),max(0.,r-.67)));
    h=min(h,1.1);
    float w=phase-1.55*h-.73*p.z+.38*p.x;
    p.xz-=h*h*vec2(.245*sin(w)+.045*sin(2.*w+.6),.105*cos(w+.5));
    r=length(p.xz); a=angleOf(p.xz);
    float best=3.;
    for(int i=0;i<5;i++){
        float f=float(i), count=i==0?10.:i==1?14.:i==2?18.:i==3?20.:22.;
        float R=.235+.096*f;
        float tilt=(.16+.272*f)*(1.-.62*closed);
        vec2 axis=vec2(sin(tilt),cos(tilt));
        vec2 side=vec2(axis.y,-axis.x);
        vec2 origin=vec2(R,-.39*R*R);
        vec2 v=vec2(r,y)-origin;
        float bound=length(v-axis*clamp(dot(axis,v),0.,1.1))-.235;
        if(bound>best)continue;
        float stepA=TAU/count;
        float id0=floor(a/stepA-f*.382);
        for(int j=0;j<2;j++){
            float id=mod(id0+float(j)+count*2.,count);
            float b=(id+f*.382)*stepA;
            vec3 rnd=vec3(hash11(id+f*28.+21.),hash11(id+f*31.+126.),hash11(id+f*33.+267.));
            vec2 radial=vec2(cos(b),sin(b));
            vec2 q=vec2(dot(p.xz,radial),y)-origin;
            float L=(.515+.22*sin(.69*f)+.26*rnd.x)*(1.-.59*closed);
            float s=dot(q,axis), u=clamp(s/L,0.,1.13);
            float bend=sin(4.6*u+rnd.z*TAU);
            float x=dot(q,side)-u*(.065*(rnd.y-.45)+.056*bend+.022*f*u)*(1.-.8*closed);
            float z=dot(p.xz,vec2(-radial.y,radial.x))-u*(.059*(rnd.z-.5)+.034*sin(u*5.+rnd.y*TAU))*(1.-.73*closed);
            float radius=(.034-.005*u+.006*sin(3.14*u)+(.015+.012*rnd.z)*exp(-sq((u-.884-.05*rnd.y)*8.)))*(.93+.17*rnd.y);
            vec3 rel=vec3(x,s-sat(u)*L,z);
            float d=length(rel)-radius;
            if(d<best){
                best=d;
                if(save){seed=rnd.x; axial=s/L; local=vec3(x,u*L,z)+rnd*13.;}
            }
        }
    }
    if(save && best<body)kind=2.;
    return joinD(body,best,.025)*.63;
}
float field(vec3 p){return min(mount(p),animal(p,false));}
vec3 normalAt(vec3 p){
    vec2 e=vec2(1.,-1.);
    return normalize(e.xyy*field(p+.00065*e.xyy)+e.yyx*field(p+.00065*e.yyx)
               +e.yxy*field(p+.00065*e.yxy)+e.xxx*field(p+.00065*e.xxx));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(.24,1.95,.52):vec3(.12,.83,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 ro=vec3(0,.858-.17*closed,0)+eye*3.+(uv.x*right+uv.y*cross(eye,right))*(macro?1.04:2.79-.77*closed);
    float t=1.15;
    vec3 p;
    for(int i=0;i<190;i++){
        p=ro-t*eye;
        float d=field(p);
        if(d<.00047 || t>6.)break;
        t+=d*.75;
    }
    vec3 n=normalAt(p);
    vec3 l=normalize(uLightMode==2?vec3(1,.13,.18):uLightMode==3?vec3(.16,.36,-1.):vec3(-.63,1.,-.22));
    float sh=1.,ao=0.,dist=.018;
    for(int i=0;i<30;i++){
        float d=animal(p+n*.009+l*dist,false);
        sh=min(sh,4.*d/dist);
        if(sh<.002 || dist>1.65)break;
        dist+=max(.014,d);
    }
    sh=sat(sh);
    for(int i=1;i<=4;i++){
        float s=.018*float(i*i);
        ao+=sat(1.-field(p+n*s)/(.61*s));
    }
    ao=exp(-ao*.38);
    float body=animal(p,true);
    if(mount(p)<body)kind=0.;
    float nl=dot(n,l), rim=sq(1.-sat(dot(n,eye)));
    float spec=pow(sat(dot(n,normalize(l+eye))),72.);
    vec3 c;
    if(kind==0.){
        float grit=fbm3(p*47.);
        float crust=smoothstep(.52,.72,fbm3(p*11.)+.28*(grit-.45));
        vec3 surface=mix(vec3(.015,.036,.047),vec3(.17,.135,.082),smoothstep(.32,.7,fbm3(p*6.)));
        surface=mix(surface,vec3(.21,.062,.058),crust);
        surface+=vec3(.18,.154,.099)*smoothstep(.65,.81,grit);
        c=surface*(.137+max(0.,nl)*sh)*ao*(.04+2.2*sq(grit));
    }else{
        float ang=angleOf(p.xz);
        float y=p.y-.81+.12*closed;
        float r=length(p.xz);
        float folds=fbm3(vec3(31.*p.x,6.*y,31.*p.z));
        float skin=fbm3(p*61.);
        float grains=smoothstep(.67,.77,noise3(p*46.+folds));
        vec3 albedo=mix(vec3(.175,.019,.022),vec3(.63,.132,.054),folds);
        albedo*=.45+skin;
        albedo+=vec3(.32,.145,.084)*grains;
        float mouth=length(p.xz*vec2(1.,2.3));
        float fan=sin(34.*ang+sin(ang*5.)+1.7*sin(r*26.+ang*3.));
        vec3 disc=mix(vec3(.055,.23,.156),vec3(.37,.54,.27),smoothstep(.21,1.,fan+skin-.54)*(.55+.45*folds));
        disc=mix(vec3(.62,.147,.052),disc,smoothstep(.095,.21,mouth+.05*skin));
        disc*=smoothstep(.038,.121,mouth)*(.53+skin);
        albedo=mix(albedo,disc,smoothstep(-.17,-.025,y));
        float u=0.;
        if(kind>1.){
            u=sat(axial);
            float m=fbm3(local*vec3(57.,16.,57.));
            albedo=mix(vec3(.075,.45,.31),vec3(.99,.213,.088),smoothstep(.15,.81,u+.31*(m-.5)));
            albedo=mix(albedo,mix(vec3(.71,.029,.101),vec3(.76,.077,.25),seed),smoothstep(.78,1.,u+.2*(m-.5)));
            float cells=noise3(local*143.);
            float pearl=smoothstep(.65,.87,noise3(local*116.+m*1.4)+.11*(cells-.45));
            albedo*=.38+.89*m+.38*cells;
            albedo+=vec3(.205,.16,.117)*pearl*(.36+.64*u);
            albedo+=vec3(.27,.14,.05)*exp(-sq((u-.77-.13*(m-.5))*13.));
            albedo=mix(disc,albedo,smoothstep(.0,.16,u));
        }
        c=albedo*(.177+.91*max(nl+.19,0.)*(.15+.85*sh)+u*(.094+.57*rim+.32*max(-nl,0.)))*ao;
        c+=vec3(.65,.91,1.)*(spec*.39*(.25+.75*sh)+.14*rim*max(n.y,0.)+.052*pow(sat(dot(n,normalize(eye+vec3(.83,.51,.18)))),14.))*ao;
    }
    float haze=smoothstep(3.28,5.28,t);
    vec3 water=vec3(.002,.026,.038)*(.26+1.7*fbm3(ro*3.3));
    c=mix(c,water,haze);
    c+=vec3(.003,.005,.009);
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    return pow(c,vec3(1./2.2));
}
void main(){
    phase=TAU*fract(uTime/3.);
    closed=sat(uOpen);
    vec3 c=render((gl_FragCoord.xy-.5*uResolution)/uResolution.y);
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1.);
}
