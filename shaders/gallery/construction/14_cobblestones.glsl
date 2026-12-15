#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-14-cobblestones
// Rain on porphyry | radiating setts, soldier courses and water pooled in the joints.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sat(float a){return clamp(a,0.,1.);}
float mask(float d,float aa){return 1.-smoothstep(-aa,aa,d);}
float box(vec2 p,vec2 b,float r){vec2 q=abs(p)-b+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
uniform float uTime;
uniform int uCamMode,uLightMode;
// ACES approximation by Krzysztof Narkowicz
vec3 film(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
float sq(float x){return x*x;}
struct Sett {float h,d,id,bed;};
Sett paving(vec2 p){
    // Settlement of the bedding under the wheel track. Water datum is z = 0.
    float bed=.065-.099*exp(-sq((p.x+.73+.16*p.y)*1.48)-sq((p.y-.08)*.73))
               +.036*(noiseAt(1.32*p)-.5);
    vec2 r=p+vec2(.89,3.9);
    float radius=length(r),lane=floor(radius/.54),mid=(lane+.5)*.54;
    bool soldier=lane==9.||lane==10.;
    float count=floor(TAU*mid/(soldier?.36:.69)+.5);
    float stepArc=TAU*mid/count;
    float s=atan(r.x,r.y+1e-7)*count/TAU+.5*mod(lane,2.)+.13;
    float k=floor(s);
    vec2 cell=vec2(mod(k,count),lane);
    float id=rnd(cell);
    // Shared boundaries, then inset independently. Chipping can only remove material.
    vec2 q=vec2((fract(s)-.5)*stepArc,radius-mid);
    float flaw=noiseAt(p*13.+id*36.);
    float chip=.018*flaw+.007*noiseAt(p*43.)+.023*smoothstep(.62,1.,flaw);
    vec2 dim=vec2(stepArc*.5,.27)-.010;
    float d=-box(q,dim,(soldier?.028:.039)+.054*id)-chip*.64;
    float wear=.065+.054*rnd(cell+13.);
    float h=bed+.042*(rnd(cell-7.)-.5)+.046*dot(q,vec2(id-.5,rnd(cell+17.)-.5))
            -.069*sq(1.-sat(d/wear))-.011*dot(q/dim,q/dim)
            +.019*(noiseAt(p*7.+id*19.)-.5)+.005*(noiseAt(p*25.)-.5);
    return Sett(max(bed-.096,h+min(0.,d)*2.),d,id,bed);
}
vec3 street(vec3 r,float blur){
    // A high strip of sky between two eaves, with warm light down the street.
    float x=r.x+.19*r.y;
    float edge=.19-abs(x)+.065*sin(19.*r.y)+.06*(fb(r.xy*27.)-.5);
    float sky=smoothstep(-blur,blur,edge)*smoothstep(.02,.34,r.z);
    vec3 env=mix(vec3(.19,.118,.09),vec3(2.65,3.85,5.25),sky);
    env+=vec3(7.,4.,1.8)*exp(-sq((x+.13)/(.062+.53*blur)) -sq((r.z-.46)/(.10+.35*blur)));
    env+=vec3(3.8,4.6,5.2)*sky*exp(-sq((r.z-.592)/(.05+.24*blur)));
    return env;
}
vec2 ring(vec2 p,vec2 center,float delay){
    float t=fract(uTime/3.+delay)*3.;
    vec2 v=p-center;
    float d=length(v),w=d-.88*t;
    float amp=.146*(1.-smoothstep(1.45,2.65,t))*smoothstep(0.,.045,t)*exp(-1.94*t)*smoothstep(0.,.04,d);
    return v/max(.001,d)*amp*cos(78.*w)*exp(-sq(w/.128));
}
vec2 waves(vec2 p){
    return ring(p,vec2(-.75,.05),.68)+ring(p,vec2(-.47,-.51),.39)
          +ring(p,vec2(-.98,.59),.07)+ring(p,vec2(-.63,.46),.85)
          +ring(p,vec2(-.84,-.36),.54)+ring(p,vec2(-.88,.20),.24);
}
float leafEdge(vec2 q){
    float t=clamp(q.x/.59,0.,1.);
    float belly=.128*pow(max(0.,sin(PI*t)),.77)*(.78+.37*t);
    belly+=.006*sin(148.*q.x)*sin(PI*t);
    return max(abs(q.y-.029*sin(PI*t))-belly,max(-q.x,q.x-.59));
}
vec3 render(vec2 v){
    vec2 uv=v*(uCamMode==1?1.38:3.46);
    vec2 ground=uv*vec2(1.,1.46)/max(.3,1.-.19*uv.y);
    if(uCamMode==1)ground+=vec2(.019,-.12);
    vec2 slope=(ground+vec2(0,3.84))/3.62;
    vec3 V=normalize(vec3(-slope,1.));
    float px=length(dFdx(ground));
    float z=.134;
    for(int i=0;i<36;i++){
        if(z<=paving(ground-slope*z).h)break;
        z-=.008;
    }
    float lo=z,hi=z+.008;
    for(int i=0;i<6;i++){
        z=.5*(lo+hi);
        if(z>paving(ground-slope*z).h)hi=z;else lo=z;
    }
    vec2 p=ground-slope*z;
    Sett s=paving(p);
    vec2 e=vec2(max(.003,px),0.);
    vec3 n=normalize(vec3(paving(p-e).h-paving(p+e).h,paving(p-e.yx).h-paving(p+e.yx).h,2.*e.x));
    vec3 L=normalize(vec3(-.62,.8,.66));
    if(uLightMode==2)L=normalize(vec3(1.,.15,.19));
    if(uLightMode==3)L=normalize(vec3(.1,1.,.36));
    float shadow=1.;
    for(int j=1;j<=5;j++){
        float t=.023*float(j*j);
        shadow=min(shadow,smoothstep(-.12,.16,L.z+(z+.004-paving(p+t*L.xy).h)/t));
    }
    float ao=.22+.78*smoothstep(-.09,.01,z-s.bed);
    vec2 stoneUV=p+s.id*57.;
    float g=fb(stoneUV*17.),grain=noiseAt(p*222.);
    float crystals=smoothstep(.69,.92,noiseAt(stoneUV*69.)+.18*(grain-.5));
    vec3 base=mix(vec3(.056,.034,.036),vec3(.168,.103,.082),s.id);
    base=mix(base,vec3(.081,.096,.11),smoothstep(.48,.62,s.id));
    base*=.32+1.24*g+.71*(grain-.5);
    base+=vec3(.105,.092,.08)*crystals*(.5+grain);
    float wet=smoothstep(.0,.062,.085-z+.075*(fb(p*3.)-.5));
    vec2 grit=vec2(noiseAt(p*88.),noiseAt(p*112.+8.))-.5;
    n=normalize(n+vec3(grit*(.48-.27*wet),0.));
    base*=.72+.49*fb(p*5.+s.id*41.);
    vec3 diff=vec3(.38,.46,.59)*ao+vec3(1.43,1.11,.81)*shadow*max(0.,dot(n,L));
    vec3 R=reflect(-V,n);
    float F=.021+.25*pow(1.-sat(dot(n,V)),5.);
    vec3 col=base*diff*(1.-.48*wet)+street(R,.23)*F*(.09+.65*wet)*ao*smoothstep(.22,.84,n.z);
    col+=vec3(.63,.48,.34)*pow(sat(dot(R,L)),72.)*shadow*wet;
    float depth=max(0.,-z);
    vec2 waterSlope=waves(ground)+.008*vec2(noiseAt(ground*16.),noiseAt(ground*14.))-.004;
    vec3 wn=normalize(vec3(waterSlope,1.));
    vec3 wr=reflect(-V,wn);
    float fres=.019+.94*pow(1.-sat(dot(V,wn)),5.);
    // Clip the sky reflection against the banks and the exposed sett faces.
    float openSky=1.;
    for(int j=1;j<=7;j++){
        float t=.006*float(j*j);
        openSky=min(openSky,smoothstep(-.16,.24,wr.z+(.001-paving(ground+wr.xy*t).h)/t));
    }
    vec3 pool=base*ao*.41*exp(-13.*depth)+vec3(.003,.006,.007)
             +street(wr,.092)*fres*(.04+.96*openSky)*smoothstep(.0,.009,depth);
    // Small crest glints share the same visibility as the sky.
    pool+=vec3(.12,.125,.13)*max(0.,-waterSlope.y)*openSky;
    col=mix(col,pool,1.-smoothstep(-px,px,z));
    vec2 leaf=rot(.24)*(ground-vec2(.217,-.031))*1.32;
    float ld=leafEdge(leaf);
    float t=sat(leaf.x/.59),y=leaf.y-.029*sin(PI*t);
    float vein=abs(fract(leaf.x*15.5-abs(y)*10.+.18*sin(leaf.x*21.))-.5);
    float freckles=fb(leaf*56.);
    float damage=smoothstep(.60,.84,freckles+ .17*exp(58.*min(ld,0.)));
    vec3 copper=mix(vec3(.28,.061,.008),vec3(.69,.219,.012),smoothstep(-.012,.009,y+.009*sin(leaf.x*31.)));
    copper*=.19+.72*fb(leaf*24.)+.46*freckles+.34*exp(-vein*23.)+.55*exp(-abs(y)*260.);
    copper*=1.-.85*damage;
    copper+=vec3(.084,.078,.072)*smoothstep(.54,.75,freckles)*smoothstep(.01,.07,y);
    copper*=.76+.39*sat(L.z)+.13*cos(vein*TAU);
    col*=.36+.64*smoothstep(-.013,.035,leafEdge(leaf-vec2(.009,-.023)));
    col=mix(col,copper,mask(ld,px));
    float stem=length(leaf-vec2(clamp(leaf.x,-.105,.017),0.))-.007;
    col=mix(col,vec3(.12,.042,.009)*(.58+.72*grain),mask(stem,px));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return film(col*(1.-.35*dot(v,v)));
}
void main(){fragColor=vec4(render(screen()),1.);}
