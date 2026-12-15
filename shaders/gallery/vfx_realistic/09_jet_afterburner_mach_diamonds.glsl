#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Jet afterburner Mach diamonds | runway test, three second throttle sweep
// Original study and visual provenance: glsl-studies credit.md#shader-vfx-realistic-lib-09-jet-afterburner-mach-diamonds
// Hash without Sine: David Hoskins. ACES fit: Krzysztof Narkowicz.
// Box, smooth union and tetrahedral gradient: Inigo Quilez. See THIRD_PARTY_NOTICES.md.
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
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

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; ++i) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float drive,phase,radius;
float sat(float a){return clamp(a,0.,1.);}

float bell(float a){return exp(-a*a);}
float angle(vec3 p){return atan(p.y,p.z+1.e-7)*16./TAU+.37;}
float bore(float x){return mix(radius,.574,sat(-x/1.02));}
vec2 hull(vec3 p){
    float x=p.x,r=length(p.yz),b=bore(x);
    float f=abs(fract(angle(p))-.5);
    float end=.018*smoothstep(.29,.46,f);
    float seam=smoothstep(.33,.41,f);
    float lip=.036-.013*seam-.009*f;
    vec2 w=vec2(max(b-r,r-b-lip),x+end)+.004;
    float shell=length(max(w,0.))+min(max(w.x,w.y),0.)-.004;
    float band=max(abs(x+.965)-.103,r-.646);
    float ring=max(abs(x+.89)-.012,r-.661);
    float casing=max(x+1.045,r-.675);
    float metal=min(shell,min(band,min(ring,casing)));
    vec3 q=p;
    q.y-=.792-.052*x;
    float c=clamp(-x-.18,0.,1.);
    float spine=sdBox(q-vec3(-1.65,0,0),vec3(1.395,.018+.079*c,.029+.127*c))-.064;
    float fin=sdBox(vec3(p.x+1.2-.54*(p.y-.85),p.y-1.5,p.z),vec3(.48,.67,.031))-.012;
    float bridge=sdBox(p-vec3(-1.76,.52,0),vec3(.55,.23,.26))-.075;
    float pod=smin(smin(spine,bridge,.11),fin,.045);
    float span=abs(p.z);
    float wing=sdBox(vec3(x+1.74-.296*span,p.y+.07+.085*span,span-1.25),
                     vec3(.58-.135*min(span,2.1),.032-.01*min(span,2.1),.88))-.008;
    pod=min(pod,wing);
    return metal<pod?vec2(metal,1.):vec2(pod,2.);
}
float dist(vec3 p){return hull(p).x;}
vec3 surface(vec3 p,float id,vec3 eye){
    vec2 k=vec2(1,-1);float e=.0012;
    vec3 n=normalize(k.xyy*dist(p+e*k.xyy)+k.yyx*dist(p+e*k.yyx)+
                     k.yxy*dist(p+e*k.yxy)+k.xxx*dist(p+e*k.xxx));
    float x=p.x,a=angle(p),s=fract(a)-.5,f=abs(s),random=hash11(floor(a)+71.);
    bool neutral=uLightMode==1;
    vec2 uv=vec2(x,a*.21);
    if(id>1.5)uv=vec2(x,p.y-p.z*.51);
    float grain=fbm2(uv*vec2(19,390));
    float stain=fbm2(uv*vec2(7,29));
    float grit=hash12(floor(uv*760.));
    float ao=1.;
    for(int i=1;i<=4;i++){
        float h=.012*float(i*i);
        ao-=.23*sat(1.-dist(p+h*n)/h);
    }
    vec3 base=vec3(.46,.47,.48);
    float gloss=1.,boost=1.;
    if(id<1.5 && x>-.86){
        if(length(p.yz)<bore(x)+.009 && n.x<.76){
            float rib=abs(fract(a*3.)-.5);
            float heat=(.055+.945*smoothstep(0.,.32,-x))*(.49+.64*stain+.36*grain);
            float liner=abs(fract(-x*15.+.12*cos(TAU*a))-.5);
            heat*=.16+.9*smoothstep(.015,.19,rib);
            heat*=.81+.24*smoothstep(.01,.24,liner);
            heat*=(.64+.64*random)*(.74+.52*fbm2(uv*vec2(6,74)));
            return neutral?vec3(.28*heat):vec3(5.8,.91,.056)*heat*(.46+.68*drive)+vec3(.12,.012,.004);
        }
        float hot=smoothstep(-.81,.14,x+stain*.26+.08*random);
        base=mix(vec3(.59,.49,.45),vec3(.21,.18,.22),hot);
        base=mix(base,vec3(.48,.285,.147),bell((hot-.68)*4.)*.74);
        boost=(.64+.55*random)*(.15+.91*grain+.54*stain+.22*grit);
        boost*=1.-.72*smoothstep(.34,.417,f);
        boost+=.31*bell((f-.308)*78.);
        boost*=1.-.43*bell((x+.066+.048*f)*302.);
        boost+=.21*bell((x+.074+.048*f)*223.);
        float stud=length(vec2(abs(x+.443)-.34,(f-.232)*.2));
        boost*=1.-.86*bell((stud-.009)*440.);
        boost+=.56*bell(stud*187.);
        n=normalize(n+vec3(.015*(stain-.5),n.z,-n.y)*(.049*(grain-.5)+.11*s));
    }else{
        if(id>1.5){base=vec3(.183,.218,.26);gloss=.26;}
        float joint=min(abs(x+.44),abs(x+.985));
        float rivet=length(vec2(joint-.028,(fract(uv.y*16.)-.5)/16.));
        boost=(.79+.32*stain+.12*grit)*(1.-.81*bell(joint*295.))*(1.-.78*bell(rivet*175.));
    }
    vec3 r=reflect(-eye,n);
    float fres=pow(1.-sat(dot(eye,n)),5.);
    float sky=sat(.48+.58*n.y);
    float key=uLightMode==2?.93:uLightMode==3?-.18:.62;
    float strip=bell((r.y-key)*6.)*smoothstep(-.45,.5,r.z);
    float rim=bell((r.y-.25)*5.)*smoothstep(.15,.97,-r.z);
    vec3 env=vec3(.048,.068,.102)*(.24+sky*sky*1.6);
    env+=vec3(.65,.84,1.)*(strip*(uLightMode==3?.11:.84)+rim*(uLightMode==3?2.4:.51))*gloss;
    env+=vec3(1.,.54,.28)*bell((r.y+.69)*13.)*.17*gloss;
    vec3 fire=vec3(1.,.215,.033)*exp(3.6*x)+vec3(.115,.21,.84)*.46;
    env+=fire*(.45+.65*drive)*(.055+sat(n.x)*.96+sat(-n.y)*step(1.5,id)*.26)*exp(.95*x);
    if(uLightMode==3)env+=vec3(.31,.57,1.)*pow(1.-sat(dot(eye,n)),2.)*.84;
    if(neutral)env=vec3(.21+.48*sky+.22*strip);
    return (base+fres*.24)*env*boost*ao;
}
// Periodic axial lattice. Adjacent samples straddle the wrap continuously.
float wind(vec2 p,float count){
    vec2 i=floor(p),u=fract(p);u=u*u*(3.-2.*u);
    vec2 a=vec2(mod(i.x,count),i.y),b=vec2(mod(i.x+1.,count),i.y);
    return mix(mix(hash12(a),hash12(b),u.x),mix(hash12(a+vec2(0,1)),hash12(b+vec2(0,1)),u.x),u.y)-.5;
}
vec3 airfield(vec3 rd,vec2 q,float eddy){
    float h=rd.y+(uCamMode==1?.16:.065)+eddy*.003*bell(q.y*1.45)*smoothstep(0.,.5,q.x);
    vec3 fog=vec3(.006,.009,.018)*(.54+.56*fbm2(q*vec2(1.,3.))+1.12*bell(h*29.));
    vec3 col=fog;
    if(h<0.){
        vec2 g=vec2(-rd.x,1.)/rd.y;
        float rough=fbm2(g*vec2(34.,96.));
        float wet=fbm2(g*vec2(3.,6.));
        float glint=smoothstep(.39,.79,rough+.68*(wet-.5)+.26*(fbm2(g*1.5)-.5));
        float ax=q.x+.18*(q.y+1.28)+.42*(rough-.5);
        float depth=bell((q.y+1.76)*1.95);
        vec3 bounce=vec3(.99,.246,.054)*bell(ax*3.7)+vec3(.11,.21,.69)*bell((ax-1.15)*.83);
        vec3 ground=vec3(.017,.019,.029)*(.46+rough*wet*1.8);
        ground+=bounce*(.025+.48*glint*glint)*depth*(.45+.7*drive);
        float joint=min(abs(fract(g.x*.57)-.5),abs(fract(g.y*.44)-.5));
        ground*=.49+.51*smoothstep(.001,.008,joint);
        col=mix(fog,ground,smoothstep(0.,.029,-h));
    }
    for(int i=0;i<23;i++){
        float j=float(i),x=hash11(j+17.)*5.-1.4;
        float size=.009+.027*hash11(j+134.);
        vec2 pos=vec2(q.x-x,h*(uCamMode==1?6.:16.)-.014-.107*hash11(j+41.));
        float d=length(pos)/size;
        vec3 light=mix(vec3(.21,.52,1.),vec3(1.,.368,.091),step(.48,hash11(j+33.)));
        col+=light*(.57*(1.-smoothstep(.51,1.17,d))+.083*bell(d*.35))*hash11(j+87.);
    }
    return col;
}
vec3 render(vec2 pixel){
    phase=fract(uTime/3.);
    drive=.5-.5*cos(TAU*(phase+.084));
    radius=.446+.026*drive+.025*sat(uOpen);
    bool macro=uCamMode==1,gray=uLightMode==1;
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    vec3 view=macro?vec3(.405,.07,1.):vec3(.214,.029,1.);
    vec3 aim=macro?vec3(.17,0,0):vec3(1.02,-.145,0);
    vec3 eye=aim+view*(macro?6.:16.);
    vec3 right=normalize(cross(vec3(0,1,0),view)),up=normalize(cross(view,right));
    vec3 rd=normalize(aim-eye+(right*uv.x+up*uv.y)*(macro?1.41:3.36));
    float mid=-eye.z/rd.z;
    vec2 q=(eye+rd*mid).xy;
    float stop=mid+2.6;
    vec3 col=vec3(0);
    bool hit=false;
    if(q.x<.62){
        float t=mid-2.45;
        for(int j=0;j<158;j++){
            vec3 p=eye+t*rd;
            vec2 m=hull(p);
            if(m.x<.00044){
                col=surface(p,m.y,-rd);hit=true;stop=t;break;
            }
            t+=m.x*.68;
            if(t>stop)break;
        }
    }
    vec2 v=vec2(q.x*2.6-13.*phase,q.y*8.);
    float eddy=wind(v,13.);
    float roll=wind(v*2.+vec2(.8,2.6)*eddy,26.);
    float lace=wind(v*vec2(5.,8.)+vec2(1.,5.)*(eddy+.42*roll),65.);
    float field=eddy+.53*roll+.29*lace+.13*wind(v*vec2(11,18)+lace,143.);
    if(!hit)col=airfield(rd,q,field);
    // Truncate the emission integral at the exit plane and any nearer opaque hit.
    float t0=mid-.96/(-rd.z),t1=min(stop,min(mid+.96/(-rd.z),-eye.x/rd.x));
    if(t1>t0 && abs(q.y)<1.11){
        float dt=(t1-t0)/64.,tr=1.;
        vec3 sum=vec3(0);
        for(int j=0;j<64;j++){
            vec3 p=eye+rd*(t0+(float(j)+.5)*dt);
            float x=p.x,r=length(p.yz);
            float mixIn=1.-exp(-1.35*x);
            float shear=wind(vec2(x*4.-20.*phase+eddy,p.z*9.+p.y*11.+roll),20.);
            float filament=wind(vec2(x*7.-35.*phase+roll,p.y*49.+p.z*6.+4.*shear+eddy),35.);
            float w=field*.67+shear*.72+.43*filament;
            // Reflected compression fronts pack closer as the core decays.
            float cell=x*(1.+.064*x)/(radius*(1.38+.43*drive));
            float u=fract(cell+.054*w*mixIn)-.5;
            float R=radius*(1.-.084*mixIn+.079*sin(TAU*cell)*exp(-.55*x));
            float edge=r-R+(.084+.276*mixIn)*mixIn*w;
            float skin=bell(edge/(.021+.068*mixIn));
            float body=1.-smoothstep(-.18,.085,edge);
            float a=abs(u)*2.;
            float cone=R*(.074+.88*a*(1.14-.14*a))*(1.+.09*u+.077*w*mixIn);
            float wave=bell((r-cone)/(.014+.009*x))*(1.-smoothstep(.54,1.,a));
            float focus=bell((u-.024)/(.113+.017*x))*bell(r/(.083+.025*x));
            float compression=bell((r-cone*.76)/(.026+.026*x))*bell((u-.04)/.21);
            float stem=bell(u/.029)*bell(r/.088);
            float decay=exp(-.41*x-.18*x*x);
            float burn=exp(-.15*x-.12*x*x)*(.38+.7*drive);
            vec3 gas=mix(vec3(.018,.143,1.),vec3(.27,.042,.63),sat(.13+.27*x+.32*r));
            vec3 light=gas*(skin*1.13+body*.134)*burn*max(.04,1.+(2.21*w+filament)*mixIn);
            light+=(wave*vec3(.42,1.06,2.4)*1.48+focus*vec3(8.2,3.72,2.27)+compression*vec3(1.2,.69,1.33)+stem*vec3(12.,4.8,.8))*decay*(.39+.76*drive);
            light+=vec3(1.76,.31,.032)*exp(-9.*x)*body;
            float sigma=(body*.32+skin*.54)*burn;
            if(gray)light=vec3((body*.19+skin*.31)*burn+(wave*.64+focus)*decay);
            sum+=light*tr*dt;
            tr*=exp(-sigma*dt);
            if(tr<.02)break;
        }
        col=col*tr+sum;
    }
    if(!gray){
        float warm=bell(q.x*4.)*bell(q.y*1.88);
        col+=(vec3(.18,.033,.002)*warm+vec3(.007,.012,.046)*bell((q.x-1.)*.61)*bell(q.y*1.45))*(.42+.68*drive);
    }
    col=col*(2.51*col+.03)/(col*(2.43*col+.59)+.14);
    col=pow(clamp(col,.001,.982),vec3(.454545));
    if(gray)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec2 p=gl_FragCoord.xy;
    if(p.x/uResolution.x<(uCamMode==1?.62:.36)){
        vec2 a=vec2(.375,.125);
        fragColor=vec4(.25*(render(p+a)+render(p-a)+render(p+vec2(-a.y,a.x))+render(p+vec2(a.y,-a.x))),1.);
    }else fragColor=vec4(render(p),1.);
}
