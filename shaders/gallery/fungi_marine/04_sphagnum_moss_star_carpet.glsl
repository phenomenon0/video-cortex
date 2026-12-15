#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Noise & Hash Utilities
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Sphagnum moss star carpet. Original study and provenance:
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi_marine-lib-04-sphagnum-moss-star-carpet
// Hash without Sine adapted from David Hoskins; ACES fit by Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md.
float sat(float x){return clamp(x,0.,1.);}
vec2 axis(float a){return vec2(cos(a),sin(a));}
vec2 perp(vec2 v){return vec2(-v.y,v.x);}
float zBest,waterZ,waterR,dewShadow;
vec2 anchor;
vec3 normal,waterN;
vec4 tissue;
vec2 lamina;
vec3 light;
float sq(float x){return x*x;}

// Orthographic upper envelope of overlapping concave scales on a bent branch.
void branch(vec2 p,float level,float angle,float len,float w,float seed,float hue,float tier){
    vec2 d=axis(angle),b=perp(d);
    float x=dot(p,d), y=dot(p,b);
    if(x< -1.5*w||x>len+1.5*w||abs(y)>2.2*w+.36*len)return;
    float bend=(seed-.5)*.58;
    float t=sat(x/len);
    float curl=sin(7.*t+seed*31.);
    y-=bend*x*t+.175*w*curl*t;
    float width=w*((.84+.18*curl)*(1.-.57*t*t));
    if(abs(y)>1.92*width)return;
    float arch=.095*sin(PI*t)-(.19-.05*tier)*t*t;
    float z=level+arch;
    float stepX=w*(.39+.14*seed);
    float end=floor(len/stepX);
    for(int row=-1;row<=1;row++){
        float r=float(row);
        float offset=.27*r;
        float start=floor(x/stepX-offset);
        for(int j=-2;j<=3;j++){
            float i=start+float(j);
            if(i<0.||i>end)continue;
            float rand=hash12(vec2(i+seed*6.,r+seed*37.7));
            float u=(i+offset+.34*(rand-.5))*stepX;
            float side=r*(.39+.28*rand);
            vec2 a=normalize(vec2(1.,side*(.61+.82*rand)+.27*(rand-.5)));
            vec2 q=vec2(x-u,y-width*side);
            vec2 v=vec2(dot(q,a),dot(q,perp(a)))/vec2(stepX*(1.33+.56*rand),width*(.41+.12*rand));
            v.y+=.32*(rand-.5)*v.x*v.x;
            v.y*=1.+.30*v.x;
            float k=1.-dot(v,v);
            if(k<=0.)continue;
            float dome=sqrt(k);
            float h=z+width*(.46*dome+.37*v.x-.16*abs(r)+.18*rand);
            if(h<=zBest)continue;
            zBest=h;
            vec2 slope=a*(.59*v.x-.42*dome)+perp(a)*(.94*v.y+.22*r+.16*sin(v.y*8.+rand*7.));
            slope.x-=2.*bend*t*slope.y+dome*(.29*cos(PI*t)-(.38-.1*tier)*t)/len;
            normal=normalize(vec3(slope.x*d+slope.y*b,dome));
            lamina=v;
            tissue=vec4(hue,.19*tier+.35*t,rand,seed);
        }
    }
}
vec3 canopy(vec2 p, bool low){
    dewShadow=1.;zBest=-2.;waterZ=-2.;normal=vec3(0,0,1);waterN=normal;tissue=vec4(0);lamina=vec2(0);
    float hood=-2.,shade=-2.;
    vec2 cell=floor(p-.5);
    for(int j=-1;j<=2;j++)for(int i=-1;i<=2;i++){
        vec2 id=cell+vec2(i,j);
        vec3 a=hash32(id+7.15);
        vec2 c=id+.17+.66*a.xy;
        vec2 q=p-c;
        float rad=length(q);
        if(rad>1.46)continue;
        vec2 rn=hash22(id+3.46);
        float wet=noise2(.47*c+8.12);
        float h=.63*noise2(.54*c+2.)+.34*rn.x;
        float scale=.93+.46*rn.y;
        float hue=.78*wet+.22*a.x;
        hood=max(hood,h+.425-.61*rad*rad);
        shade=max(shade,h+.41-.83*sq(length(q+.35*light.xy))-.35*light.z);
        if(rad>1.39)continue;
        float angle=TAU*a.z;
        for(int l=-1;l<4;l++){
            float tier=float(l);
            float L=scale*(.72-.19*max(0.,tier));
            if(rad>L*1.24+.24)continue;
            int count=a.y>.67?6:5;
            for(int k=0;k<6;k++){
                if(k>=count)break;
                float seed=hash12(id+vec2(float(k)*13.2+1.,tier*3.6+18.));
                float theta=angle+TAU*float(k)/float(count)+.63*tier+(seed-.5)*.56;
                branch(q,h+.098*tier+.078*(seed-.5),theta,L*(.74+.41*seed),scale*(.115-.018*tier),seed,hue,tier);
            }
        }
        if(!low && rn.x>.49){
            float R=(.033+.072*a.y*a.y)*(1.-.48*uOpen);
            vec2 center=c+axis(angle+1.26)*(.125+.07*rn.y);
            vec2 v=(p-center)/R;
            float footprint=length(v+.48*light.xy);
            dewShadow=min(dewShadow,.39+.61*smoothstep(.68,1.47,footprint));
            float k=1.-dot(v,v);
            if(k>0.){
                float z=h+.30+R*(sqrt(k)+.48);
                if(z>waterZ){waterZ=z;anchor=center;waterR=R;waterN=vec3(v,sqrt(k));}
            }
        }
    }
    float occlusion=exp(-5.9*max(0.,hood-zBest));
    float sun=smoothstep(-.12,.18,zBest-shade);
    if(uLightMode==3) sun=.26+.65*sun;
    float tip=tissue.y;
    float gold=smoothstep(.30,.86,tissue.x+.06*tissue.z);
    vec3 albedo=mix(vec3(.018,.13,.062),vec3(.52,.21,.029),gold);
    albedo=mix(albedo,mix(vec3(.28,.124,.025),vec3(.57,.027,.039),sat(tip+gold*.52)),uOpen);
    float edge=smoothstep(.66,1.,length(lamina));
    albedo=mix(albedo,mix(vec3(.17,.55,.21),vec3(.75,.68,.19),gold),sat(tip*.68+.19*tissue.w)*(1.-uOpen));
    float cells=noise2(lamina*vec2(7.,14.)+tissue.z*75.);
    albedo*=(.51+.61*tip+.47*tissue.z)*(.72+.45*cells)*(.51+.49*smoothstep(-.36,.6,lamina.x));
    albedo+=vec3(.21,.24,.12)*edge*(.55+.42*lamina.x);
    vec3 H=normalize(light+vec3(0,0,1));
    float ndl=dot(normal,light);
    float spec=pow(sat(dot(normal,H)),50.);
    vec3 col=albedo*(vec3(.16,.23,.26)+sun*vec3(1.16,1.03,.79)*(.2+.8*sat(ndl)));
    col+=sun*spec*(.08+.26*cells);
    // Thin margins transmit the light incident on the lower face.
    col+=albedo*(.26+.86*edge)*sat(-ndl)*(.59+.41*sun);
    col*=occlusion*(.42+.73*smoothstep(.21,.87,noise2(.56*p+2.)));

    return col;
}
vec3 sampleMoss(vec2 p){
    vec3 c=canopy(p,false);
    c*=dewShadow;
    float height=zBest;
    if(waterZ>0.){
        // Resolve contact against the actual topmost scale at the bead axis.
        vec3 n=waterN;
        float R=waterR;
        vec2 center=anchor;
        vec3 base=canopy(center,true);
        float seat=zBest;
        if(seat+R*(.49+n.z)>height && seat> -1.){
            vec3 lens=canopy(center+R*n.xy*(.48-.32*(1.-n.z)),true);
            vec3 H=normalize(light+vec3(0,0,1));
            float glint=pow(sat(dot(n,H)),142.);
            float focus=pow(sat(dot(n,normalize(vec3(-light.xy,.54)))),16.);
            float sky=smoothstep(.33,.76,n.y)*smoothstep(.25,.83,n.z);
            c=mix(lens,base,.2)*(.025+.51*n.z*n.z)+vec3(.57,.74,.28)*focus*.72+
              vec3(.71,.85,.98)*(.085*pow(1.-n.z,3.)+.12*sky+glint*3.);
            height=seat;
        }
    }
    if(height< -1.) c=.09*canopy(p*1.34+13.6,true);
    return c+vec3(.004,.005,.003);
}
void main(){
    float phase=TAU*fract(uTime/3.);
    light=normalize(vec3(axis(2.35+.96*sin(phase)),.79+.32*cos(phase)));
    if(uLightMode==2)light=normalize(vec3(axis(.42+.7*sin(phase)),.19));
    if(uLightMode==3)light=normalize(vec3(axis(1.6+.61*sin(phase)),-.32));
    float px=(uCamMode==1?1.92:5.15)/uResolution.y;
    vec2 p=mat2(.96,.28,-.28,.96)*(gl_FragCoord.xy-.5*uResolution.xy)*px+vec2(.54,.35);
    vec3 c=vec3(0);
    for(int i=0;i<3;i++){
        c+=sampleMoss(p+.36*px*axis(float(i)*TAU/3.+.2))/3.;
    }
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
