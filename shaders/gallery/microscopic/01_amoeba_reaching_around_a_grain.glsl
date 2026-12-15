#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
const float TAU=6.28318530718;
float t,a,reach,swallow;
vec2 tide,L,grain;
float seal,tension;
mat2 rot(float x){float s=sin(x),c=cos(x);return mat2(c,s,-s,c);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
vec3 hash(vec2 p){
    uvec3 k=uvec3(ivec2(p),13);
    k=(k^k.yzx)*uvec3(1597334677u,3812015801u,2798796415u);
    k=(k^(k.zxy>>13u))*2246822519u;
    return vec3(k^(k>>16u))/4294967296.;
}
float n(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash(i).x,hash(i+vec2(1,0)).x,f.x),
    mix(hash(i+vec2(0,1)).x,hash(i+1.).x,f.x),f.y)-.5;
}
float fog(vec2 p){return n(p)+.52*n(rot(.8)*p*2.2)+.29*n(p*4.7)+.15*n(p*10.6);}
vec2 flow(vec2 p){return vec2(n(p),n(p+33.7));}
// Polynomial smooth minimum (Inigo Quilez).
float joinD(float x,float y,float w){
    return min(x,y)-.25*w*sq(max(0.,1.-abs(x-y)/w));
}
float arm(vec2 p,float side){
    p.y*=side;
    float start=smoothstep(.1,1.15,t+.09*side);
    float wrap=smoothstep(.83,1.69,t-.052*side);
    float retract=smoothstep(2.23,3.,t);
    float x=mix(.035,.57,start)-.52*swallow;
    x=mix(x,.035,retract);
    float r=.276-.19*swallow*(1.-smoothstep(2.55,3.,t));
    // Clamp a radial projection to a circular arc. The distal tip
    // thins under extension and broadens as the two fronts fuse.
    float angle=.18+1.57*wrap*(1.-retract);
    vec2 end=vec2(sin(angle),cos(angle));
    vec2 local=p-vec2(x,.018*side);
    vec2 radial=local*inversesqrt(max(dot(local,local),1e-9));
    if(local.x<0. || local.x*end.y>local.y*end.x)
    radial=dot(local,end)>local.y?end:vec2(0.,1.);
    float u=sat(length(radial-vec2(0.,1.))/length(end-vec2(0.,1.)));
    u=mix(u,.5,1.-smoothstep(.0,.12,length(local)));
    u*=smoothstep(-.05,.065,local.x);
    float d=length(local-r*radial)-mix(.148,.094+.036*seal,u)
    -.013*side*cos(4.*u+a)+.013*tension*u;
    vec2 v=vec2(x+.24,r+.027*side-.214);
    float h=sat(dot(p-vec2(-.24,.214),v)/dot(v,v));
    float stem=length(p-vec2(-.24,.214)-h*v)-mix(.233,.14,h);
    return joinD(stem,d,.069);
}
float body(vec2 q){
    float pull=smoothstep(.05,.7,q.x)*tension;
    vec2 p=q+(.083-.055*pull)*flow(4.2*q+.24*tide)
    +(.016-.01*pull)*flow(q*13.-.53*tide)+.004*flow(48.*q+tide);
    p.y*=1.+.064*pull;
    float d=length((p+vec2(.408,.01))*vec2(.94,1.04))-.554+.059*reach;
    d=joinD(d,length(p-vec2(-.78+.086*reach,.235))-.217,.21);
    d=joinD(d,length(p-vec2(-1.006+.134*reach,.075+.056*tide.y))-.116,.107);
    d=joinD(d,length(p-vec2(-.71,-.299+.106*reach))-.171,.09);
    d=joinD(d,length(p-vec2(-.365+.087*tide.x,.47-.139*reach))-.157,.121);
    d=joinD(d,length(p-vec2(-.12,-.454+.124*reach))-.144,.111);
    d=joinD(d,joinD(arm(p,1.),arm(p,-1.),.04+.108*seal),.23);
    // The sealed food pocket follows the captured grain as the lobes collapse.
    float pocket=length((q-grain)*vec2(.98,1.04))-.111-.006*n(27.*q+tide);
    return -joinD(-d,pocket+.52*(1.-seal),.044);
}
// Suspended lenses with a bright refracting crescent on the far side.
vec3 lenses(vec2 p,float blur,float density){
    vec3 col=vec3(0);
    vec2 block=floor(p-.5);
    for(int j=0;j<2;j++)for(int i=0;i<2;i++){
        vec2 id=block+vec2(i,j);
        vec3 h=hash(id);
        if(h.z>density)continue;
        float size=.057+.315*sq(h.z/density);
        vec2 dv=p-id-.14-.72*h.xy;
        float dist2=dot(dv,dv);
        if(dist2>.406)continue;
        vec2 v=dv/size;
        float r=length(v);
        float m=dot(v,L)/(r+.001);
        float k=.5+.49*m;
        float f=blur+.034/size;
        vec3 dye=mix(vec3(.29,.75,.84),vec3(1.4,.76,.26),smoothstep(.47,.8,h.x));
        col+=(1.-smoothstep(.253,.405,dist2))*dye*(bell((r-.84)/f)*(.11+k*k)/(.5+4.*f)+.17*bell(r)
        +.78*bell(length(v+.47*L)/(f+.16)));
    }
    return col;
}
// Phase contrast at the boundary of a fluid-filled vacuole.
vec3 vacuole(vec3 base,vec2 v){
    float r=length(v);
    if(r>1.4)return base;
    float incidence=dot(v,L);
    vec3 bright=vec3(.52,.97,.91);
    vec3 liquid=base*.114+vec3(.01,.034,.052)+bright*.093*sq(incidence-.12);
    liquid+=bright*.43*bell(length(v-.54*L)/.19);
    vec3 outCol=mix(liquid,base,smoothstep(.91,1.11,r));
    return outCol+bright*(.069+.37*sq(incidence-.36))*bell((r-.896)/.067)
    +vec3(.24,.47,.68)*.25*bell((r-1.061)/.053);
}
vec3 aces(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
    t=3.*fract(uTime/3.);a=TAU*t/3.;
    tide=vec2(cos(a),sin(a));
    reach=.5-.5*cos(a);
    swallow=smoothstep(1.86,2.91,t);
    grain=vec2(.91-.36*smoothstep(0.,1.48,t)-.52*swallow,.029+.022*sin(2.*a+.7));
    seal=smoothstep(1.41,1.83,t)*(1.-smoothstep(2.56,2.94,t));
    tension=smoothstep(.22,1.23,t)*(1.-smoothstep(1.42,2.,t));
    L=uLightMode==2?vec2(.96,-.28):vec2(-.28,.96);
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 p=rot(-.36)*uv;
    if(uCamMode==1)p=p*.4+vec2(.443,.04);
    float px=(uCamMode==1?.8:2.)/uResolution.y;
    float d=body(p);
    vec2 water=p+.018*tide;
    float cloud=fog(water*1.7+flow(water*2.2));
    vec3 bg=vec3(.003,.009,.022)+vec3(.012,.049,.064)*sq(.68+cloud)*(.76+p.y*.32);
    if(d>-.155){
        vec3 clearWater=bg;
        bg+=.072*lenses(water*2.6,.74,.72)+.035*lenses(water*6.7+.25*tide,.45,.64);
        bg+=.06*lenses(18.*water-.31*tide,.27,.26)+.158*lenses(46.*water+tide,.15,.077);
        bg=mix(clearWater,bg,smoothstep(-.155,-.049,d));
    }
    vec2 grad=vec2(dFdx(d),dFdy(d));
    vec2 normal=rot(-.36)*grad/max(length(grad),.000001);
    float facing=.5+.5*dot(normal,L);
    float key=.062+1.24*sq(facing)+.245*sq(1.-facing);
    if(uLightMode==2)key=2.1*sq(sq(facing))+.046;
    if(uLightMode==3)key=1.7-.85*facing;
    vec3 ice=vec3(.38,.89,1.);
    vec3 col=bg*(1.-.49*bell(d/.054))+ice*.045*key*bell(d/.058);
    if(d<px){
        // Advect inclusions in counter-rotating streams toward the tips.
        vec2 stream=p-vec2(.11,.0);
        vec2 curl=vec2(.23-abs(stream.y),stream.x*stream.y*3.)*bell(stream.x/.46);
        vec2 q=p-curl*(.32*reach+.13*tide.y)-vec2(.157*reach,.029*tide.y)*(.68+.45*p.x);
        q+=.06*flow(q*3.4+.32*tide)+.019*flow(q*9.-.31*tide);
        float pulp=fog(q*13.+flow(q*9.));
        float fines=n(q*175.)+.5*n(q*343.);
        float inner=smoothstep(.038,.16,-d+.067*pulp);
        vec3 cell=bg*.61+ice*(.024+.038*key*bell((d+.031)/.028));
        if(inner>0.){
            vec3 gel=vec3(.037,.105,.109)*(.94+.69*pulp+.31*fines);
            gel+=.125*lenses(q*13.,.29,.94)+.23*lenses(q*41.+.31*tide,.11,.9);
            gel+=.41*lenses(q*7.4+.17*tide,.012,.74)+.48*lenses(q*23.6,.035,.65);
            gel+=vec3(.58,.87,.87)*.31*sq(max(fines+.23,0.));
            vec2 z=rot(.48)*(p+vec2(.47-.087*reach,.014)-.025*tide+.019*flow(p*13.))*vec2(.82,1.16);
            float nucleus=length(z);
            if(nucleus<.2){
                vec3 core=vec3(.065,.082,.143)*(.89+.65*fog(z*32.)+.29*fines)+.28*lenses(z*29.,.05,.83);
                core*=.77+.51*dot(z,L)/.15;
                core+=vec3(.28,.35,.49)*sq(.64+fog(54.*z+flow(z*16.)))*.39;
                core+=vec3(.48,.79,.84)*.25*bell((nucleus-.118)/.009);
                core*=1.-.82*bell(length(z+vec2(.025,-.016))/.041);
                gel=mix(gel,core,(1.-smoothstep(.118,.147,nucleus)));
                gel+=vec3(.45,.67,.93)*(.28*bell((nucleus-.138)/.005)+.09*bell((nucleus-.145)/.013));
            }
            vec2 drift=p-.18*curl*reach-vec2(.112*reach,.018*tide.x)+.015*flow(p*9.5+tide*.48);
            gel=vacuole(gel,(drift+vec2(.31,-.225))/.092);
            gel=vacuole(gel,(drift+vec2(.17,-.214))/.038);
            gel=vacuole(gel,(drift+vec2(.24,.128))/.062);
            gel=vacuole(gel,(drift+vec2(.673,.119))/.046);
            gel=vacuole(gel,(drift-vec2(.205,-.253))/.051);
            gel*=.78+.53*pulp+.26*fog(q*6.)+.23*p.y;
            cell+=inner*gel*(1.-.63*uOpen);
        }
        // Cortical striae bend with the local flow. Short ripples on the
        // relaxed membrane flatten as the advancing edge is stretched.
        float stria=n(vec2(29.*q.x+3.*pulp,151.*q.y+2.6*pulp));
        float cortex=bell((d+.036+.004*pulp)/.022);
        cell+=vec3(.48,.8,.86)*cortex*(.028+.061*key)*sq(.78+fines+stria);
        cell+=ice*(.023+.036*tension)*key*bell((d+.048)/.033)*(.54+stria);
        col=mix(col,cell,1.-smoothstep(-px,px,d));
    }
    if(abs(d)<.091){
        float ripple=.76+.56*n(p*91.)+.32*n(p*21.+tide);
        float w=max(.0036,px*.88);
        float under=seal*(1.-smoothstep(.123,.24,length(p-grain)));
        key*=1.-.42*under;
        col+=key*ripple*(ice*(.33*bell((d+.008)/.009)+.21*bell((d+.023)/.003))
        +vec3(.93,1.,.88)*1.21*bell((d+.002)/w)+vec3(.32,.42,.97)*.35*bell((d-.004)/w));
        col+=vec3(.65,.95,.94)*sq(max(0.,ripple-.53))*key*bell((d+.012+.005*ripple)/.0024);
    }
    // A suspended food grain enters focus and is drawn under the cortex.
    vec2 g=p-grain;
    if(dot(g,g)<.36){
        // The enclosed pocket takes on refracted green light from the cytoplasm.
        float cavity=length(g);
        col=mix(col,col*.55+vec3(.008,.052,.049),seal*.75*(1.-smoothstep(.096,.127,cavity)));
        g=rot(.49+.9*t)*g*vec2(.86,1.16);
        float rad=length(g)+.007*fog(g*61.);
        float vis=smoothstep(0.,.36,t)*(1.-smoothstep(2.27,2.93,t));
        vec3 gold=vec3(1.,.34,.046);
        col+=gold*vis*.097*bell(rad/.145);
        if(rad<.087){
            float dust=fog(55.*g)+.36*n(175.*g);
            vec3 food=gold*(.42+.48*dust+.32*bell(rad/.057))+.27*lenses(g*58.,.05,1.);
            food+=vec3(1.,.65,.22)*(.81*bell((rad-.074)/.006)+.53*bell(length(g-vec2(-.027,.041))/.021));
            food*=.77+.49*dot(g,rot(.49+.9*t)*L)/.086;
            food+=gold*.42*bell((rad-.068)/.002);
            // Fine pits and a translucent granular shell on the rotating grain.
            float pits=n(g*132.+flow(g*59.));
            food*=.91+.47*pits;
            food+=vec3(1.,.66,.24)*(.6*bell((rad-.079)/.0017)+.31*bell((pits-.3)/.078));
            food=mix(food,food*vec3(.63,.85,1.)+vec3(.013,.039,.055),seal*swallow);
            col=mix(col,food,vis*(1.-smoothstep(.078,.084,rad)));
        }
    }
    col*=1.-.21*dot(uv,uv);
    if(uLightMode==3)col*=vec3(.69,.81,1.33);
    if(uLightMode==1)col=vec3(dot(col,vec3(.213,.715,.072)));
    col=pow(aces(max(col,vec3(.003))),vec3(.454545));
    col+=.019*(hash(gl_FragCoord.xy).x-.5);
    fragColor=vec4(col,1.);
}
