#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-12-rust-spread
// Water has lifted the enamel around the barrel and fasteners of a steel hinge.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
uniform float uOpen;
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

float sq(float v) { return v*v; }

float gauss(float v) { return exp(-v*v); }

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float px; float pixel(){return px;}

vec2 screen() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }

float inside(float d) { return 1.0-smoothstep(-.65*pixel(),.65*pixel(),d); }

float box(vec2 p,vec2 halfSize,float radius) {
    vec2 d=abs(p)-halfSize+radius;
    return length(max(d,0.0))+min(max(d.x,d.y),0.0)-radius;
}

// A surface-mounted butterfly hinge. Dimensions in units of 50 mm.
float plate(vec2 q){
    vec2 a=abs(q);
    float y=.46-.14*smoothstep(.19,.73,a.x);
    float blank=box(vec2(a.x-.373,q.y),vec2(.373,y),.083);
    float notch=(q.x<0.?1.:-1.)*(.163-a.y);
    return max(blank,min(.121-a.x,notch+.005));
}
float barrel(vec2 q){
    return max(box(q,vec2(.106,.46),.008),.004-abs(abs(q.y)-.163));
}
float ramp(float d,float w){return smoothstep(-w,w,d);}
float sampleHeight(float d,float w){return sqrt(max(0.,1.-sq(clamp(1.+d/w,0.,1.))));}
vec3 grade(vec3 c){
    c=max(c,vec3(0));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    px=(uCamMode==1?.69:1.58)/min(uResolution.x,uResolution.y);
    vec2 p=screen();
    vec2 q=rot(-.145)*p+(uCamMode==1?vec2(-.311,-.024):vec2(.015,-.073));
    float t=6.2831853*fract(uTime/3.);
    float age=.5-.5*cos(t+.33);
    vec3 L=normalize(vec3(-.85,.79,1.06));
    if(uLightMode==2)L=normalize(vec3(-1.,.26,.25));
    if(uLightMode==3)L=normalize(vec3(.45,1.,.35));
    vec2 light=L.xy/L.z;
    vec2 s=q-sign(q)*vec2(.51,.166);
    float d=plate(q), b=barrel(q),r=length(s),ds=r-.078;
    float leaf=inside(d),roll=inside(b),head=inside(ds);
    float pin=inside(box(q,vec2(.055,.478),.009));
    float mount=max(max(leaf,roll),pin);
    float grain=fbm(q*vec2(11.,3.));
    vec2 wood=q+vec2(.028*grain+.002*noise2(q*vec2(23.,5.)),0);
    float fiber=fbm(wood*vec2(135.,5.));
    float thread=noise2(wood*vec2(310.,6.));
    float split=smoothstep(.71,.91,fiber+.13*thread+.08*grain);
    float check=smoothstep(.63,.84,noise2(wood*vec2(69.,2.))+.08*fiber)
               *smoothstep(.54,.85,thread);
    float seam=abs(q.x)-.012;
    float grit=noise2(q*425.);
    float dry=fbm(q*6.+56.);
    float trail=0.;
    for(int i=0;i<3;i++){
        float x=i==0?-.53:i==1?.474:.021;
        float y=i==2?-.46:-.337;
        float run=y-q.y+.04*(dry-.5);
        float flow=q.x-x+.025*(grain-.5)+.007*(fiber-.5);
        trail+=ramp(run,.028)*exp(-max(run,0.)*3.)*(.58*gauss(flow/.062)+.65*gauss((flow+.022)/.011));
    }
    vec3 door=mix(vec3(.019,.054,.064),vec3(.058,.149,.151),grain);
    door*=.67+.63*fiber+.13*grit-.26*split-.47*check;
    door=mix(door,vec3(.17,.049,.012),clamp(trail*(.43+.45*fiber)*(.63+.37*age),0.,1.));
    float hwood=.0015*fiber+.00042*grit-.0008*split-.001*check+.00038*thread+.009*smoothstep(0.,.017,seam);
    float occlusion=(.09+.91*ramp(seam,.004))*(1.-.61*exp(-max(d,0.)*64.));
    float shade=smoothstep(-.019,.019,plate(q+.041*light))
                *smoothstep(-.055,.055,barrel(q+.115*light));
    // Map the rolled surface by arc length.
    float theta=asin(clamp(q.x/.106,-1.,1.));
    vec2 uv=b<0.?vec2(.106*theta+3.,q.y):q;
    float coarse=fbm(uv*6.7), scale=fbm(uv*33.+8.);
    float flake=noise2(uv*112.), sand=noise2(uv*273.);
    float cluster=.365*(coarse-.5)+.096*(scale-.48)+.036*(flake-.5)+.017*(sand-.5)+.009*(grit-.5);
    float origin=min(min(-d,ds+.016),abs(q.x)-.092);
    origin=mix(origin,min(abs(abs(q.y)-.163),.46-abs(q.y))*.84,roll);
    float field=origin+.027-.116*age+cluster;
    float rust=1.-ramp(field,.012);
    float lift=gauss((field-.014)/.017);
    float pit=smoothstep(.55,.85,1.-.54*flake-.32*sand-.14*grit);
    // New oxide at the advancing front, dark compact scale in persistently damp crevices.
    float fresh=ramp(field+.055,.063);
    float bloom=smoothstep(.12,.88,.43*scale+.39*coarse+.18*flake+.14*(sand-.5)+.32*(fresh-.5));
    vec3 oxide=mix(vec3(.034,.013,.009),vec3(.37,.083,.019),bloom);
    oxide=mix(oxide,vec3(.55,.187,.033),smoothstep(.64,.85,.55*scale+.25*flake+.20*fresh));
    oxide*=.78+.42*grit-.42*pit;
    vec3 paint=mix(vec3(.155,.273,.233),vec3(.384,.47,.371),dry);
    paint*=.91+.16*scale+.08*grit;
    paint=mix(paint,vec3(.53,.4,.203),lift*.55);
    vec3 metal=mix(paint,oxide,rust);
    float height=.003*scale+.00037*sand+.00022*grit+.0027*lift
        +rust*(-.004+.0016*(flake-.5)+.001*(sand-.5)-.003*pit);
    float edge=sampleHeight(d,.015);
    height+=mix(.014*edge,.008*sampleHeight(b,.008),roll);
    float ao=(1.-.59*exp(-max(ds,0.)*130.))*(1.-.48*exp(-max(b,0.)*43.));
    ao=mix(ao,.35+.65*sampleHeight(b,.009),roll);
    float shadow=smoothstep(-.044,.044,box(q+.093*light,vec2(.124,.46),.03));
    ao*=mix(1.,.59+.41*cos(theta),roll);
    float bearing=abs(abs(q.y)-.163);
    float worn=roll*(1.-ramp(bearing-.014,.005))*(.56+.44*scale);
    metal=mix(metal,vec3(.078,.058,.038),worn);
    float pinFace=pin*(1.-roll);
    metal=mix(metal,vec3(.093,.067,.041)*(.6+.6*grit),pinFace);
    ao=mix(ao,.56,pinFace);
    shadow=mix(shadow,1.,roll)*smoothstep(-.011,.011,length(s+.019*light)-.074);
    // Domed fastener with chamfered screwdriver recess.
    vec2 slot=rot(.73+sign(q.x)*.69+sign(q.y)*1.05)*s;
    float cut=abs(slot.y)-.009;
    float dome=sqrt(max(.01,1.-sq(min(1.,r/.083))));
    float scab=smoothstep(.46,.65,scale+.16*age+.17*(sand-.5)-.11*dome);
    vec3 screw=mix(vec3(.19,.161,.121),oxide,scab);
    float bright=gauss((cut-.003)/.003)+gauss((ds+.006)/.004);
    screw+=vec3(.26,.239,.196)*bright*(1.-.8*scab);
    screw*=.075+.925*ramp(cut,.003);
    float sh=.023*dome+.009*sampleHeight(ds,.009)+.007*smoothstep(-.002,.004,cut)+.00032*grit+.001*scab*flake;
    height=mix(height,sh,head);
    metal=mix(metal,screw,head);
    ao=mix(ao,1.,head);
    shadow=mix(shadow,1.,head);
    vec3 albedo=mix(door,metal,mount);
    float z=mix(hwood,height,mount);
    vec2 slope=rot(-.145)*vec2(dFdx(z),dFdy(z))/px;
    vec3 n=normalize(vec3(-slope,1.));
    n.xz=rot(-theta*roll)*n.xz;
    float visibility=mix(shade,shadow,mount);
    float aoAll=mix(occlusion,ao,mount);
    float diffuse=max(0.,dot(n,L));
    vec3 R=reflect(vec3(0,0,-1),n);
    float gloss=mix(.008,mix(.055,.006,rust),mount);
    gloss=mix(gloss,mix(.19,.009,scab)*ramp(cut,.003),head);
    gloss+=.10*worn+.11*pinFace+.028*roll*(.5+scale)*(1.-.69*rust);
    float sky=gauss((R.y-.55)/.35)*smoothstep(-.2,.3,R.z);
    float window=gauss((R.x+.69)/.31)*smoothstep(-.5,.1,R.z);
    vec3 c=albedo*(vec3(.23,.265,.32)+visibility*diffuse*vec3(1.08,.94,.79));
    c+=gloss*(.12+.89*sky+1.23*window+2.*pow(max(0.,dot(R,L)),22.))*(.26+.74*visibility);
    c*=mix(1.,.64+.36*cos(theta),roll);
    c*=aoAll*(1.-.36*rust*lift*mount);
    c*=exp(-.48*dot(p-vec2(-.21,.22),p-vec2(-.21,.22)));
    c=grade(c);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
