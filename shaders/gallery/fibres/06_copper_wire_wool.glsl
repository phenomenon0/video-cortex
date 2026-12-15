#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-06-copper-wire-wool
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

precision highp int;
// Compressed coils of drawn copper. Optical references retained from the study:
// Johnson & Christy (1972), Gulbrandsen (2014), Ward (1992), Kajiya & Kay (1989).
uniform int uCamMode, uLightMode;
uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uInternalLight;
uniform float uExposure;
uniform int   uLightMask;
uniform float uSeed;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    int preset=uLightMode>=2?uLightMode:uLightPreset;
    int mask=length(uCamPos)<.001 && uLightMask==0?7:uLightMask;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((mask & 4) != 0) ? 1.0 : 0.0;
    float rimBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        // Front / Key
        rig.keyDir  = normalize(vec3(0.42, 0.58, 0.70));
        rig.keyCol  = vec3(1.00, 0.96, 0.90) * 3.8 * mKey;
        rig.fillDir = normalize(vec3(-0.68, 0.28, 0.65));
        rig.fillCol = vec3(0.50, 0.64, 0.85) * 0.55 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        // Grazing / Raking: bright stretched copper highlights across side coils, deep dark crevices
        rig.keyDir  = normalize(vec3(0.95, 0.22, 0.20));
        rig.keyCol  = vec3(1.00, 0.90, 0.78) * 4.6 * mKey;
        rig.fillDir = normalize(vec3(-0.65, 0.30, 0.52));
        rig.fillCol = vec3(0.40, 0.52, 0.74) * 0.24 * mFill;
        rig.rimDir  = normalize(vec3(-0.88, 0.16, -0.44));
        rig.rimCol  = vec3(0.95, 0.82, 0.68) * 0.65 * mRim;
    } else if (preset == 3) {
        // Backlit: dark opaque metallic core silhouette with blazing burnished copper rim curls
        rig.keyDir  = normalize(vec3(-0.20, 0.38, -0.90));
        rig.keyCol  = vec3(1.00, 0.88, 0.72) * (4.4 + 1.5 * rimBoost) * mKey;
        rig.fillDir = normalize(vec3(0.35, 0.30, 0.88));
        rig.fillCol = vec3(0.42, 0.54, 0.76) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(0.48, 0.42, -0.77));
        rig.rimCol  = vec3(1.00, 0.86, 0.70) * (1.8 + 0.9 * rimBoost) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.45, 0.55, 0.70));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 4.0 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.32, 0.55));
        rig.fillCol = vec3(0.48, 0.60, 0.82) * 0.38 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.5, 0.38, -0.86));
        rig.rimCol  = vec3(1.00, 0.86, 0.72) * (1.2 + 0.7 * rimBoost) * mRim;
    } else {
        // Hero: warm crisp side-top key + cool studio fill + burnished copper rim
        rig.keyDir  = normalize(vec3(0.55, 0.58, 0.60));
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 3.8 * mKey;
        rig.fillDir = normalize(vec3(-0.72, 0.32, 0.58));
        rig.fillCol = vec3(0.48, 0.62, 0.84) * 0.42 * mFill;
        rig.rimDir  = normalize(vec3(-0.35, 0.45, -0.82));
        rig.rimCol  = vec3(1.00, 0.86, 0.70) * (2.4 + 1.0 * rimBoost) * mRim;
    }
    return rig;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

const vec3 sizePad=vec3(.735,.418,.555);
const float floorY=-.426;
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
struct Bundle { vec3 center,along,down,A,B; float phase,turns; };
vec3 curl(Bundle b,float s){
    float a=s*b.turns+b.phase;
    float h=a+.43*sin(a*.51+b.phase)+.19*sin(1.34*a);
    float r=(1.+.21*sin(.68*a)+.11*cos(1.8*a))*(1.-.32*s*s);
    vec3 p=b.center+s*b.along-s*s*b.down+r*(b.A*cos(h)+b.B*sin(h));
    // Return both tails toward the interior and flatten only the bearing turns.
    p*=1.-.58*smoothstep(.73,1.,abs(s));
    float h0=p.y-floorY-.005;
    p.y=floorY+.005+.5*(h0+sqrt(h0*h0+.000005));
    return p;
}
struct Wire {float z,id,d,r,s,twist,bend;vec3 T;};
Wire trace(vec3 ro,vec3 rd,float px,out Wire rear){
    Wire w=Wire(20.,0.,0.,0.,0.,0.,0.,vec3(1,0,0));
    rear=w;
    for(int i=0;i<398;i++){
        float k=float(i);
        vec3 f=hash31(k+12.4+uSeed),g=hash31(k*3.32+41.7+uSeed);
        float y=1.-2.*(k+.5)/398., a=k*2.399963+.21*f.x+uSeed;
        vec3 n=vec3(cos(a)*sqrt(1.-y*y),y,sin(a)*sqrt(1.-y*y));
        vec3 c=sizePad*n*(.79+.24*g.x);
        vec3 delta=c-ro;
        float z=dot(delta,rd);
        vec3 offset=delta-z*rd;
        // The inward tails extend past the outer curl bounds.
        vec3 tail=.42*c-ro;
        vec3 base=tail-dot(tail,rd)*rd;
        vec3 axis=base-offset;
        vec3 nearest=offset+axis*sat(-dot(offset,axis)/max(dot(axis,axis),1.e-9));
        if(dot(nearest,nearest)>.47*.47)continue;
        if(min(z,dot(tail,rd))>w.z+.47)continue;
        vec3 normal=normalize(n/sizePad);
        vec3 side=normalize(cross(normal,vec3(0,1,0)));
        vec3 D=side*cos(f.y*PI)+cross(normal,side)*sin(f.y*PI);
        vec3 X=cross(normal,D);
        float radius=.033+.052*f.z;
        Bundle b=Bundle(c,D*(.145+.095*g.y),normal*.225,
          radius*(X+D*(g.z-.5)),radius*(normal*.88+D*(f.x-.5)),g.z*TAU,PI*(3.4+1.7*f.y));
        vec3 p=curl(b,-1.)-ro;
        float r=.0033+.00155*g.y;
        const int count=80;
        float ds=2./float(count);
        for(int j=1;j<=count;j++){
            float s=float(j)*ds-1.;
            vec3 q=curl(b,s)-ro;
            vec3 U=q-p;
            vec3 l=U-rd*dot(U,rd);
            vec3 m=p-rd*dot(p,rd);
            float t=sat(-dot(l,m)/max(dot(l,l),1.e-12));
            vec3 error=m+t*l;
            if(dot(error,error)<sq(r+.007+px)&&dot(p,rd)<w.z+.10){
                float u=s+(t-1.)*ds;
                // Project onto the continuous curve, including across segment joins.
                for(int m2=0;m2<4;m2++){
                    vec3 point=curl(b,u)-ro;
                    vec3 prev=curl(b,u-.002)-ro, nextP=curl(b,u+.002)-ro;
                    vec3 du=(nextP-prev)*250.;
                    vec3 curvature=(prev+nextP-2.*point)*250000.;
                    vec3 tangent=du-rd*dot(du,rd);
                    float denom=dot(tangent,tangent)+dot(point-rd*dot(point,rd),curvature);
                    u=clamp(u-clamp(dot(point,tangent)/max(denom,.00001),-.018,.018),-1.,1.);
                }
                vec3 mid=curl(b,u)-ro;
                vec3 T=normalize(curl(b,u+.001)-curl(b,u-.001)+vec3(1.e-8));
                vec3 R=normalize(cross(rd,T)+vec3(1.e-8));
                float d=-dot(mid,R);
                float depth=dot(mid,rd);
                float roll=u*13.+g.z*TAU+1.3*sin(u*8.+g.x*9.);
                vec3 W=normalize(cross(T,D)+vec3(1.e-7));
                W=W*cos(roll)+cross(T,W)*sin(roll);
                // Near a view-aligned turn, blend toward its rounded end-on envelope.
                float face=smoothstep(.93,.999,abs(dot(rd,T)));
                float width=r*sqrt(mix(.115+.885*sq(dot(R,W)),.52,face));
                vec3 err=mid-depth*rd;
                if(dot(err,err)<sq(width+.52*px)&&depth<rear.z&&depth>0.){
                    // At a foreshortened bend the closest point may be a cap.
                    // Use its radial error when the projected tangent collapses.
                    float scale=sq(r/width);
                    float axial=abs(dot(err,cross(rd,R)));
                    if(axial>.00018 && abs(u)<.999)continue;
                    Wire candidate=Wire(depth,g.z,d,width,u,(1.-face)*.885*scale*dot(W,R)*dot(W,cross(R,T)),mix(.339*scale,1.,face),T);
                    if(depth<w.z){
                        if(g.z!=w.id||abs(u-w.s)>.04)rear=w;
                        w=candidate;
                    }else if(g.z!=w.id||abs(u-w.s)>.04)rear=candidate;
                }
            }
            p=q;
        }
    }
    return w;
}
vec3 copper(vec3 p,vec3 N,vec3 T,vec3 V,float ao,float id,LightRig rig){
    vec3 tint=mix(vec3(.99,.588,.38),vec3(.82,.35,.195),id);
    vec3 R=reflect(-V,N);
    vec3 env=mix(vec3(.025,.015,.012),vec3(.29,.25,.24),smoothstep(.22,.77,R.y));
    vec3 col=tint*env*.86;
    col+=vec3(.28,.36,.45)*tint*smoothstep(.93,.998,dot(R,normalize(vec3(-1.,.32,.14))));
    vec3 outer=normalize(p/(sizePad*sizePad));
    for(int j=0;j<3;j++){
        vec3 L=j==0?rig.keyDir:j==1?rig.fillDir:rig.rimDir;
        vec3 lc=j==0?rig.keyCol:j==1?rig.fillCol:rig.rimCol;
        vec3 H=normalize(L+V+vec3(1.e-7));
        float fac=sat(dot(N,L));
        float lit=smoothstep(-.45,.9,dot(outer,L));
        float spec=exp(-sq(dot(T,H)/.175)-sq(dot(cross(N,T),H)/.29));
        vec3 F=mix(tint,vec3(.98),pow(1.-sat(dot(V,H)),5.));
        col+=lc*(F*spec*fac*2.55+tint*tint*(.023+.092*fac))*(.09+.91*lit);
    }
    return vec3(.009,.004,.003)+ao*col*1.58;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 ro=length(uCamPos)<.001?vec3(.15,.25,2.3):uCamPos;
    vec3 fw=normalize(uCamTarget-ro+vec3(1.e-7));
    vec3 rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 up=cross(rt,fw);
    float lens=.5/tan(.5*radians(uCamFov>1.?uCamFov:35.));
    if(uCamMode==1)lens*=2.5;
    vec3 rd=normalize(fw*lens+uv.x*rt+uv.y*up);
    float px=1.86/(lens*uResolution.y);
    float a=TAU*fract(uTime/3.);
    LightRig rig=getLightRig();
    if(uLightPreset!=4){
        float angle=(uLightMode>=2||uLightPreset>0?.28:1.04)*cos(a+1.64);
        rig.keyDir.xz=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*rig.keyDir.xz;
        rig.keyDir=normalize(rig.keyDir+vec3(0,.28*sin(a+1.64),0));
    }
    vec3 bg=vec3(.019,.025,.032)*(.9+.45*uv.y-.44*dot(uv,uv));
    if(rd.y<-.0001){
        vec2 ground=(ro+rd*((floorY-ro.y)/rd.y)).xz;
        float shadow=exp(-dot(ground*vec2(1.40,2.15),ground*vec2(1.40,2.15)));
        bg*=1.-.89*shadow;
        float contact=exp(-dot(ground*vec2(2.,3.4),ground*vec2(2.,3.4)));
        bg*=1.-.55*contact;
        bg+=vec3(.037,.042,.048)*exp(-dot(ground,ground)*.48)*(1.-shadow);
    }
    Wire rear; Wire first=trace(ro,rd,px,rear);
    vec3 col=bg;
    for(int layer=0;layer<2;layer++){
        Wire w=rear; if(layer==1)w=first;
        if(w.z>=19.)continue;
        vec3 p=ro+rd*w.z;
        vec3 side=normalize(cross(rd,w.T)+vec3(1.e-8));
        float x=clamp(w.d/w.r,-.98,.98);
        float slope=w.bend*x/sqrt(1.-x*x)-w.twist;
        // Shallow longitudinal die marks in the rolled stock.
        slope+=.034*sin(12.*x+w.id*41.+.3*sin(30.*w.s));
        vec3 N=normalize(side*slope+cross(side,w.T));
        float ao=(.023+.977*smoothstep(.665,1.065,length(p/sizePad)))*smoothstep(floorY-.04,floorY+.25,p.y);
        if(layer==0)ao*=.68;
        col=mix(col,copper(p,N,w.T,-rd,ao,w.id,rig),1.-smoothstep(w.r-.52*px,w.r+.52*px,abs(w.d)));
        if(uDebugMode==1)col=.5+.5*N;
        if(uDebugMode==2)col=.5+.45*cos(TAU*(w.id+vec3(0,.33,.67)));
        if(uDebugMode==3)col=vec3(ao,ao*.75,.15);
    }
    if(uDebugMode==0)col=pow(acesToneMap(max(col,0.)*(uExposure>.05?uExposure:1.)),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
